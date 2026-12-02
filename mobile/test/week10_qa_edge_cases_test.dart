import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/core/location/location_service.dart';
import 'package:smart_closet/core/network/api_service.dart';
import 'package:smart_closet/core/storage/local_backup_manager.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/storage/zip_archive.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/clothes_add_screen.dart';
import 'package:smart_closet/services/vision/on_device_vision_service.dart';
import 'package:smart_closet/services/weather/on_device_weather_service.dart';
import 'package:smart_closet/widgets/backup_restore_sheet.dart';

Uint8List _rgbaBuffer(
  int width,
  int height, {
  required (int r, int g, int b, int a) Function(int x, int y) pixelAt,
}) {
  final out = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final (r, g, b, a) = pixelAt(x, y);
      final off = (y * width + x) * 4;
      out[off] = r;
      out[off + 1] = g;
      out[off + 2] = b;
      out[off + 3] = a;
    }
  }
  return out;
}

class _StubHttpClientAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubHttpClientAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _StubLocationService extends LocationService {
  @override
  Future<LocationResult> getCurrentLocation() async {
    return LocationResult.success(LocationCoordinates.seoulDefault);
  }
}

class _TestDarkVisionService extends OnDeviceVisionService {
  final Uint8List rgba;
  final int width;
  final int height;

  _TestDarkVisionService({
    required this.rgba,
    required this.width,
    required this.height,
  }) : super(isAndroidOverride: false);

  @override
  Future<({Uint8List rgba, int width, int height})> decodeRgba(
    Uint8List bytes,
  ) async {
    return (rgba: rgba, width: width, height: height);
  }
}

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('W10-01: ClothesAddScreen Dark Photo Manual Fallback', () {
    late Directory tempDir;
    late DatabaseHelper dbHelper;
    late LocalFileManager fileManager;
    late ClothesDao dao;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('w10_add_qa_');
      dbHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'closet.db'),
      );
      await dbHelper.database;
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(tempDir.path, 'docs'))..createSync(recursive: true),
      );
      await fileManager.init();
      dao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
    });

    tearDown(() async {
      await dbHelper.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('shows Korean dark-photo guidance in manual state and allows manual registration', (tester) async {
      final darkRgba = _rgbaBuffer(80, 80, pixelAt: (x, y) => (4, 4, 4, 255));
      final darkBytes = OnDeviceVisionService.encodeRgbaPng(darkRgba, 80, 80);
      final darkPhoto = File(p.join(tempDir.path, 'dark_input.png'))
        ..writeAsBytesSync(darkBytes);

      final vision = _TestDarkVisionService(
        rgba: darkRgba,
        width: 80,
        height: 80,
      );
      final api = ApiService(visionService: vision);
      final closetNotifier = ClosetNotifier(dao: dao, loadImmediately: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [closetProvider.overrideWith((ref) => closetNotifier)],
          child: MaterialApp(
            home: ClothesAddScreen(
              api: api,
              fileManager: fileManager,
              initialPhoto: darkPhoto,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('수동 등록 모드'), findsOneWidget);
      expect(find.textContaining('사진이 너무 어두워'), findsWidgets);

      // Dismiss SnackBar before scrolling/tapping bottom widgets
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // User confirms category manually via dropdown and saves original photo
      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>).first);
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('상의').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('내 옷장에 등록하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('내 옷장에 등록하기'));
      await tester.pumpAndSettle();

      final items = await dao.getAll();
      expect(items, hasLength(1));
      expect(items.first.category, equals('상의'));
      expect(items.first.cleanImagePath, isNull);
    });
  });

  group('W10-01: Abnormal Weather & Manual Temperature Bounds', () {
    test('rejects physically impossible Open-Meteo metrics without polluting cache or WeatherNotifier', () async {
      double reportedTemp = 120.0;
      double reportedWind = 3.0;
      int calls = 0;

      final dio = Dio();
      dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
        calls++;
        return ResponseBody.fromString(
          jsonEncode({
            'current': {
              'time': '2026-12-02T04:00',
              'temperature_2m': reportedTemp,
              'apparent_temperature': reportedTemp - 1.0,
              'relative_humidity_2m': 50,
              'weather_code': 0,
              'wind_speed_10m': reportedWind,
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = OnDeviceWeatherService(dio: dio);

      // 120°C rejected and not cached
      await expectLater(
        service.fetchCurrentWeather(lat: 37.56, lon: 126.97),
        throwsFormatException,
      );
      expect(calls, equals(1));

      // -95°C rejected and not cached
      reportedTemp = -95.0;
      await expectLater(
        service.fetchCurrentWeather(lat: 37.56, lon: 126.97),
        throwsFormatException,
      );
      expect(calls, equals(2));

      // Wind speed 300 m/s rejected
      reportedTemp = 15.0;
      reportedWind = 300.0;
      await expectLater(
        service.fetchCurrentWeather(lat: 37.56, lon: 126.97),
        throwsFormatException,
      );
      expect(calls, equals(3));

      // Valid recovery succeeds (proving prior bad responses were not cached)
      reportedWind = 2.0;
      final ok = await service.fetchCurrentWeather(lat: 37.56, lon: 126.97);
      expect(calls, equals(4));
      expect(ok['temperature'], equals(15.0));

      // WeatherData.fromJson also enforces physical bounds
      expect(
        () => WeatherData.fromJson({...ok, 'temperature': 99.0}),
        throwsFormatException,
      );

      // WeatherNotifier preserves prior valid weather as stale when upstream suddenly returns abnormal temp
      final api = ApiService(weatherService: service);
      final notifier = WeatherNotifier(
        api: api,
        location: _StubLocationService(),
        loadImmediately: false,
      );
      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.success));
      expect(notifier.state.currentWeather?.temperature, equals(15.0));

      service.clearCache();
      reportedTemp = 130.0;
      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.stale));
      expect(notifier.state.currentWeather?.temperature, equals(15.0));
    });

    test('RecommendationNotifier.setManualTemperature rejects out-of-range temperatures', () async {
      final dbDir = await Directory.systemTemp.createTemp('w10_rec_bounds_');
      final dbHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(dbDir.path, 'rec.db'),
      );
      await dbHelper.database;
      final files = LocalFileManager.inDirectory(
        Directory(p.join(dbDir.path, 'docs'))..createSync(recursive: true),
      );
      await files.init();
      final recNotifier = RecommendationNotifier(
        clothesDao: ClothesDao(dbHelper: dbHelper, fileManager: files),
        outfitDao: OutfitDao(dbHelper: dbHelper),
        loadImmediately: false,
      );
      addTearDown(() async {
        recNotifier.dispose();
        await dbHelper.close();
        if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
      });

      await expectLater(
        recNotifier.setManualTemperature(80.0),
        throwsArgumentError,
      );
      await expectLater(
        recNotifier.setManualTemperature(-60.0),
        throwsArgumentError,
      );
      expect(recNotifier.state.isUsingManualTemperature, isFalse);
    });
  });

  group('W10-01: Backup Abnormal Data & Missing File UI Guard', () {
    late Directory root;
    late DatabaseHelper dbHelper;
    late LocalFileManager fileManager;
    late ClothesDao clothesDao;
    late OutfitDao outfitDao;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('w10_backup_qa_');
      dbHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(root.path, 'closet.db'),
      );
      await dbHelper.database;
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(root.path, 'docs'))..createSync(recursive: true),
      );
      await fileManager.init();
      clothesDao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
      outfitDao = OutfitDao(dbHelper: dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('rejects backup ZIP with out-of-range outfit_weather temperature and preserves existing data', () async {
      final origFile = File(p.join(root.path, 'orig.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);
      final savedOrig = await fileManager.saveOriginalImage(origFile);
      await clothesDao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: savedOrig,
          category: '상의',
          color: 'White',
          season: '사계절',
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );

      final badManifest = {
        'format_version': LocalBackupManager.formatVersion,
        'db_version': DatabaseHelper.dbVersion,
        'exported_at': DateTime.utc(2026, 12, 2).toIso8601String(),
        'tables': {
          'clothes': [
            {
              'clothes_id': 99,
              'image_path': 'clothes/new.jpg',
              'clean_image_path': null,
              'category': '하의',
              'created_at': DateTime.utc(2026, 12, 2).toIso8601String(),
            },
          ],
          'outfits': [
            {
              'outfit_id': 10,
              'name': '이상 기온 코디',
              'rating': 5,
              'created_at': DateTime.utc(2026, 12, 2).toIso8601String(),
            },
          ],
          'outfit_clothes': [
            {
              'outfit_id': 10,
              'clothes_id': 99,
              'layer_role': 'bottom',
              'z_index': 10,
            },
          ],
          'outfit_weather': [
            {
              'outfit_id': 10,
              'temperature': 999.0,
              'feels_like': 999.0,
              'weather_condition': 'Clear',
              'recorded_date': '2026-12-02',
              'created_at': DateTime.utc(2026, 12, 2).toIso8601String(),
            },
          ],
        },
      };
      final badZip = File(p.join(root.path, 'bad_temp.zip'))
        ..writeAsBytesSync(
          ZipArchive.encode([
            ZipArchiveEntry(
              name: 'manifest.json',
              bytes: Uint8List.fromList(utf8.encode(jsonEncode(badManifest))),
            ),
            ZipArchiveEntry(
              name: 'clothes/new.jpg',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ]),
        );

      final manager = LocalBackupManager(
        dbHelper: dbHelper,
        fileManager: fileManager,
      );
      await expectLater(
        manager.restoreBackup(badZip),
        throwsA(isA<BackupException>()),
      );

      final remaining = await clothesDao.getAll();
      expect(remaining, hasLength(1));
      expect(remaining.first.category, equals('상의'));
      expect((await fileManager.resolveFile(savedOrig))?.existsSync(), isTrue);
    });

    testWidgets('BackupRestoreSheet renders safely even if a listed backup file is deleted externally', (tester) async {
      final manager = LocalBackupManager(
        dbHelper: dbHelper,
        fileManager: fileManager,
      );
      final exportRes = await manager.exportBackup();
      expect(exportRes.file.existsSync(), isTrue);

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      final recNotifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        loadImmediately: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closetProvider.overrideWith((ref) => closetNotifier),
            outfitProvider.overrideWith((ref) => outfitNotifier),
            recommendationProvider.overrideWith((ref) => recNotifier),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: BackupRestoreSheet(backupManager: manager),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('restore_backup_0')), findsOneWidget);

      // Delete the backup file externally and trigger a rebuild
      exportRes.file.deleteSync();
      await tester.tap(find.text('저장된 백업 목록'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
