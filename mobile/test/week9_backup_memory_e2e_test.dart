import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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
import 'package:smart_closet/core/theme/app_theme.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/clothes_add_screen.dart';
import 'package:smart_closet/screens/home_screen.dart';
import 'package:smart_closet/widgets/cloth_card.dart';
import 'package:smart_closet/widgets/clothes_image_widget.dart';
import 'package:smart_closet/widgets/masonry_closet_grid.dart';

Uint8List _makeRgbaPng(int width, int height, {int r = 40, int g = 100, int b = 200, int a = 255}) {
  Uint8List chunk(String type, List<int> data) {
    final typeBytes = ascii.encode(type);
    final crcInput = Uint8List.fromList([...typeBytes, ...data]);
    final crc = ZipArchive.crc32(crcInput);
    final bd = ByteData(8 + data.length + 4);
    bd.setUint32(0, data.length, Endian.big);
    for (int i = 0; i < 4; i++) {
      bd.setUint8(4 + i, typeBytes[i]);
    }
    for (int i = 0; i < data.length; i++) {
      bd.setUint8(8 + i, data[i]);
    }
    bd.setUint32(8 + data.length, crc, Endian.big);
    return bd.buffer.asUint8List();
  }

  final ihdr = ByteData(13);
  ihdr.setUint32(0, width, Endian.big);
  ihdr.setUint32(4, height, Endian.big);
  ihdr.setUint8(8, 8);
  ihdr.setUint8(9, 6);
  ihdr.setUint8(10, 0);
  ihdr.setUint8(11, 0);
  ihdr.setUint8(12, 0);

  final rowStride = 1 + width * 4;
  final rawPixels = Uint8List(height * rowStride);
  for (int y = 0; y < height; y++) {
    final rowStart = y * rowStride;
    rawPixels[rowStart] = 0;
    for (int x = 0; x < width; x++) {
      final px = rowStart + 1 + x * 4;
      rawPixels[px] = r;
      rawPixels[px + 1] = g;
      rawPixels[px + 2] = b;
      rawPixels[px + 3] = a;
    }
  }
  final compressed = ZLibCodec().encode(rawPixels);

  final builder = BytesBuilder();
  builder.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  builder.add(chunk('IHDR', ihdr.buffer.asUint8List()));
  builder.add(chunk('IDAT', compressed));
  builder.add(chunk('IEND', const []));
  return builder.toBytes();
}

class _OfflineApiService extends ApiService {
  @override
  Future<AiAnalysisResult> segmentAndTag(File file, {CancelToken? cancelToken}) {
    throw DioException(
      requestOptions: RequestOptions(path: '/ai/segment-and-tag'),
      type: DioExceptionType.connectionError,
      message: 'Network unreachable',
    );
  }

  @override
  Future<Response> getCurrentWeather({double lat = 37.5665, double lon = 126.9780}) {
    throw DioException(
      requestOptions: RequestOptions(path: '/weather/current'),
      type: DioExceptionType.connectionError,
      message: 'Network unreachable',
    );
  }
}

void main() {
  sqfliteFfiInit();

  group('W9-01: ZipArchive Codec & Security Guards', () {
    test('encodes and decodes UTF-8 JSON and binary PNG with CRC32 verification', () {
      final png = _makeRgbaPng(120, 160);
      final jsonBytes = Uint8List.fromList(utf8.encode('{"title":"초가을 코디"}'));
      final encoded = ZipArchive.encode([
        ZipArchiveEntry(name: 'manifest.json', bytes: jsonBytes),
        ZipArchiveEntry(name: 'clothes/clean_1.png', bytes: png),
      ]);

      final decoded = ZipArchive.decode(encoded);
      expect(decoded, hasLength(2));
      expect(decoded[0].name, equals('manifest.json'));
      expect(utf8.decode(decoded[0].bytes), equals('{"title":"초가을 코디"}'));
      expect(decoded[1].name, equals('clothes/clean_1.png'));
      expect(decoded[1].bytes, equals(png));
    });

    test('rejects corrupted CRC, Zip Slip traversal paths, and Zip Bomb limits', () {
      final encoded = ZipArchive.encode([
        ZipArchiveEntry(name: 'manifest.json', bytes: Uint8List.fromList(utf8.encode('{"ok":true}'))),
      ]);
      // Flip one payload byte to invalidate CRC32
      final tampered = Uint8List.fromList(encoded);
      tampered[45] ^= 0xff;
      expect(() => ZipArchive.decode(tampered), throwsFormatException);

      // Zip Slip path traversal check on encode & decode
      expect(
        () => ZipArchive.encode([
          ZipArchiveEntry(name: '../evil.txt', bytes: Uint8List.fromList([1, 2, 3])),
        ]),
        throwsFormatException,
      );
      expect(
        () => ZipArchive.encode([
          ZipArchiveEntry(name: '/abs/evil.txt', bytes: Uint8List.fromList([1, 2, 3])),
        ]),
        throwsFormatException,
      );

      // Zip Bomb size limit enforcement
      final bigData = Uint8List(4096);
      final bigZip = ZipArchive.encode([
        ZipArchiveEntry(name: 'big.bin', bytes: bigData),
      ]);
      expect(
        () => ZipArchive.decode(bigZip, maxEntryBytes: 1024),
        throwsFormatException,
      );
      expect(
        () => ZipArchive.decode(bigZip, maxTotalBytes: 2048),
        throwsFormatException,
      );
    });
  });

  group('W9-01: LocalBackupManager Export, Cross-Device Restore & Rollback Safety', () {
    late Directory srcRoot;
    late Directory dstRoot;
    late DatabaseHelper srcDb;
    late DatabaseHelper dstDb;
    late LocalFileManager srcFiles;
    late LocalFileManager dstFiles;
    late ClothesDao srcClothesDao;
    late OutfitDao srcOutfitDao;
    late ClothesDao dstClothesDao;
    late OutfitDao dstOutfitDao;

    setUp(() async {
      srcRoot = await Directory.systemTemp.createTemp('w9_backup_src_');
      dstRoot = await Directory.systemTemp.createTemp('w9_backup_dst_');

      srcDb = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(srcRoot.path, 'src.db'),
      );
      dstDb = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(dstRoot.path, 'dst.db'),
      );
      await srcDb.database;
      await dstDb.database;

      srcFiles = LocalFileManager.inDirectory(
        Directory(p.join(srcRoot.path, 'docs'))..createSync(recursive: true),
      );
      dstFiles = LocalFileManager.inDirectory(
        Directory(p.join(dstRoot.path, 'docs'))..createSync(recursive: true),
      );
      await srcFiles.init();
      await dstFiles.init();

      srcClothesDao = ClothesDao(dbHelper: srcDb, fileManager: srcFiles);
      srcOutfitDao = OutfitDao(dbHelper: srcDb);
      dstClothesDao = ClothesDao(dbHelper: dstDb, fileManager: dstFiles);
      dstOutfitDao = OutfitDao(dbHelper: dstDb);
    });

    tearDown(() async {
      await srcDb.close();
      await dstDb.close();
      if (srcRoot.existsSync()) srcRoot.deleteSync(recursive: true);
      if (dstRoot.existsSync()) dstRoot.deleteSync(recursive: true);
    });

    test('exports ZIP from source device and restores 100% identically onto fresh device', () async {
      final origSrcFile = File(p.join(srcRoot.path, 'cam_top.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final savedOrigTop = await srcFiles.saveOriginalImage(origSrcFile);
      final cleanTopBytes = _makeRgbaPng(160, 200, r: 30, g: 80, b: 180);
      final savedCleanTop = await srcFiles.saveCleanImageFromBase64(base64Encode(cleanTopBytes));

      final origBottomFile = File(p.join(srcRoot.path, 'cam_bottom.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 5, 6, 7, 8]);
      final savedOrigBottom = await srcFiles.saveOriginalImage(origBottomFile);

      final topId = await srcClothesDao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: savedOrigTop,
          cleanImagePath: savedCleanTop,
          category: '상의',
          subCategory: '옥스포드 셔츠',
          color: 'Blue',
          colorHex: '#2864C8',
          season: '봄, 가을',
          material: '면',
          pattern: '단색',
          styleTags: '댄디',
          createdAt: DateTime.utc(2026, 11, 20, 9),
        ),
      );
      final bottomId = await srcClothesDao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: savedOrigBottom,
          category: '하의',
          subCategory: '슬랙스',
          color: 'Black',
          colorHex: '#1E1E1E',
          season: '사계절',
          createdAt: DateTime.utc(2026, 11, 20, 10),
        ),
      );

      final now = DateTime(2026, 11, 25, 13, 0);
      await srcOutfitDao.insertOutfit(
        name: '가을 캔버스 룩',
        description: '테스트 코디 메모',
        rating: 5,
        now: now,
        items: [
          OutfitItemInput(
            clothesId: topId,
            layerRole: 'top',
            zIndex: 20,
            posX: 0.42,
            posY: 0.31,
            scale: 1.25,
            rotation: 0.15,
          ),
          OutfitItemInput(
            clothesId: bottomId,
            layerRole: 'bottom',
            zIndex: 10,
            posX: 0.51,
            posY: 0.68,
            scale: 1.0,
            rotation: -0.1,
          ),
        ],
        weather: OutfitWeatherInfo(
          temperature: 14.5,
          feelsLike: 13.0,
          weatherCondition: 'Clear',
          humidity: 48,
          windSpeed: 2.3,
        ),
      );
      await srcOutfitDao.insertOutfit(
        name: '날씨 없는 코디',
        rating: 4,
        now: now,
        items: [OutfitItemInput(clothesId: topId, layerRole: 'top', zIndex: 20)],
      );

      final srcManager = LocalBackupManager(
        dbHelper: srcDb,
        fileManager: srcFiles,
        clock: () => DateTime.utc(2026, 11, 25, 4, 0),
      );
      final exportRes = await srcManager.exportBackup();
      expect(exportRes.file.existsSync(), isTrue);
      expect(exportRes.summary.clothesCount, equals(2));
      expect(exportRes.summary.outfitsCount, equals(2));
      expect(exportRes.summary.imageCount, equals(3));
      expect(exportRes.missingImagePaths, isEmpty);

      // Restore onto completely separate device root
      final dstManager = LocalBackupManager(
        dbHelper: dstDb,
        fileManager: dstFiles,
        clock: () => DateTime.utc(2026, 11, 25, 5, 0),
      );
      final summary = await dstManager.inspectBackup(exportRes.file);
      expect(summary.clothesCount, equals(2));
      expect(summary.outfitsCount, equals(2));

      final restoreRes = await dstManager.restoreBackup(exportRes.file);
      expect(restoreRes.clothesCount, equals(2));
      expect(restoreRes.outfitsCount, equals(2));
      expect(restoreRes.restoredImageCount, equals(3));
      expect(restoreRes.missingImagePaths, isEmpty);

      final restoredClothes = await dstClothesDao.getAll();
      expect(restoredClothes, hasLength(2));
      final restoredTop = restoredClothes.firstWhere((c) => c.clothesId == topId);
      expect(restoredTop.colorHex, equals('#2864C8'));
      expect(restoredTop.subCategory, equals('옥스포드 셔츠'));
      final restoredTopOrig = await dstFiles.resolveFile(restoredTop.imagePath);
      final restoredTopClean = await dstFiles.resolveFile(restoredTop.cleanImagePath);
      expect(restoredTopOrig?.readAsBytesSync(), equals(origSrcFile.readAsBytesSync()));
      expect(restoredTopClean?.readAsBytesSync(), equals(cleanTopBytes));

      final restoredOutfits = await dstOutfitDao.getAllOutfits();
      expect(restoredOutfits, hasLength(2));
      final canvasOutfit = restoredOutfits.firstWhere((o) => o.name == '가을 캔버스 룩');
      expect(canvasOutfit.weather?.temperature, equals(14.5));
      expect(canvasOutfit.weather?.weatherCondition, equals('Clear'));
      expect(canvasOutfit.items, hasLength(2));
      final restoredTopItem = canvasOutfit.items.firstWhere((i) => i.clothes.clothesId == topId);
      expect(restoredTopItem.posX, closeTo(0.42, 0.001));
      expect(restoredTopItem.posY, closeTo(0.31, 0.001));
      expect(restoredTopItem.scale, closeTo(1.25, 0.001));
      expect(restoredTopItem.rotation, closeTo(0.15, 0.001));

      final noWeatherOutfit = restoredOutfits.firstWhere((o) => o.name == '날씨 없는 코디');
      expect(noWeatherOutfit.weather, isNull);
    });

    test('corrupted or FK-broken backup leaves live DB and sandbox images completely intact', () async {
      final origFile = File(p.join(srcRoot.path, 'existing.jpg'))
        ..writeAsBytesSync([10, 20, 30, 40]);
      final savedPath = await srcFiles.saveOriginalImage(origFile);
      final existingId = await srcClothesDao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: savedPath,
          category: '상의',
          subCategory: '보존 대상 셔츠',
          createdAt: DateTime.utc(2026, 11, 25),
        ),
      );

      final brokenManifest = {
        'format_version': 1,
        'db_version': DatabaseHelper.dbVersion,
        'exported_at': '2026-11-25T00:00:00Z',
        'tables': {
          'clothes': [
            {
              'clothes_id': 1,
              'image_path': 'clothes/ghost.jpg',
              'category': '상의',
              'created_at': '2026-11-25T00:00:00Z',
            }
          ],
          'outfits': [
            {
              'outfit_id': 1,
              'name': 'broken',
              'rating': 5,
              'created_at': '2026-11-25T00:00:00Z',
            }
          ],
          'outfit_clothes': [
            {
              'outfit_id': 1,
              'clothes_id': 999, // Broken FK reference
              'layer_role': 'top',
              'z_index': 20,
            }
          ],
          'outfit_weather': [],
        },
      };
      final brokenZipFile = File(p.join(srcRoot.path, 'broken.zip'))
        ..writeAsBytesSync(
          ZipArchive.encode([
            ZipArchiveEntry(
              name: 'manifest.json',
              bytes: Uint8List.fromList(utf8.encode(jsonEncode(brokenManifest))),
            ),
          ]),
        );

      final manager = LocalBackupManager(dbHelper: srcDb, fileManager: srcFiles);
      await expectLater(
        manager.restoreBackup(brokenZipFile),
        throwsA(isA<BackupException>()),
      );

      // Existing data must be untouched
      final liveClothes = await srcClothesDao.getAll();
      expect(liveClothes, hasLength(1));
      expect(liveClothes.single.clothesId, equals(existingId));
      expect(liveClothes.single.subCategory, equals('보존 대상 셔츠'));
      final liveFile = await srcFiles.resolveFile(savedPath);
      expect(liveFile?.existsSync(), isTrue);
    });
  });

  group('W9-01 UI: BackupRestoreSheet Flow & Responsive Layout', () {
    late Directory tempDir;
    late DatabaseHelper dbHelper;
    late LocalFileManager fileManager;
    late ClothesDao dao;
    late OutfitDao oDao;
    late LocalBackupManager backupManager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('w9_backup_ui_');
      dbHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'ui.db'),
      );
      await dbHelper.database;
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(tempDir.path, 'docs'))..createSync(recursive: true),
      );
      await fileManager.init();
      LocalFileManager.setTestInstance(fileManager);
      dao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
      oDao = OutfitDao(dbHelper: dbHelper);
      backupManager = LocalBackupManager(
        dbHelper: dbHelper,
        fileManager: fileManager,
      );
    });

    tearDown(() async {
      LocalFileManager.setTestInstance(null);
      await dbHelper.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('HomeScreen backup modal exports, deletes item, and restores it cleanly at 360px 1.5x scale', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final srcImg = File(p.join(tempDir.path, 'item.png'))
        ..writeAsBytesSync(_makeRgbaPng(100, 100));
      final saved = await fileManager.saveOriginalImage(srcImg);
      final insertedId = await dao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: saved,
          category: '상의',
          subCategory: '백업 테스트 니트',
          color: 'Navy',
          createdAt: DateTime.utc(2026, 11, 25),
        ),
      );

      final closetNotifier = ClosetNotifier(dao: dao, loadImmediately: true);
      final outfitNotifier = OutfitNotifier(dao: oDao, loadImmediately: true);
      final weatherNotifier = WeatherNotifier(
        api: _OfflineApiService(),
        location: LocationService(isLocationServiceEnabled: () async => false),
        loadImmediately: false,
      );
      final recNotifier = RecommendationNotifier(
        clothesDao: dao,
        outfitDao: oDao,
        loadImmediately: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closetProvider.overrideWith((_) => closetNotifier),
            outfitProvider.overrideWith((_) => outfitNotifier),
            weatherProvider.overrideWith((_) => weatherNotifier),
            recommendationProvider.overrideWith((_) => recNotifier),
          ],
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: HomeScreen(backupManager: backupManager),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('backup_restore_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('create_backup_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('의류 1벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('restore_backup_0')), findsOneWidget);

      // Delete the item from live DB while sheet is open
      await closetNotifier.deleteClothes(insertedId);
      expect(await dao.getCount(), equals(0));

      // Tap restore and confirm dialog
      await tester.tap(find.byKey(const ValueKey('restore_backup_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm_restore_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('복원 완료: 의류 1벌'), findsOneWidget);
      expect(await dao.getCount(), equals(1));
      expect(closetNotifier.state.items, hasLength(1));
      expect(closetNotifier.state.items.single.subCategory, equals('백업 테스트 니트'));
      expect(tester.takeException(), isNull);
    });
  });

  group('W9-02: Mobile Image Memory Optimization & Grid Rendering', () {
    late Directory tempDir;
    late LocalFileManager fileManager;

    setUp(() async {
      ClothCard.clearAspectRatioCache();
      tempDir = await Directory.systemTemp.createTemp('w9_img_opt_');
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(tempDir.path, 'docs'))..createSync(recursive: true),
      );
      await fileManager.init();
    });

    tearDown(() {
      ClothCard.clearAspectRatioCache();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('ClothesImageWidget wraps local images in ResizeImage with bounded cacheWidth and preserves aspect ratio', (tester) async {
      final pngBytes = _makeRgbaPng(800, 800);
      final savedPath = await fileManager.saveCleanImageFromBase64(base64Encode(pngBytes));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2.0),
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 180,
                height: 200,
                child: ClothesImageWidget(
                  imagePath: savedPath,
                  fileManager: fileManager,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final imageWidget = tester.widget<Image>(find.byType(Image));
      expect(imageWidget.image, isA<ResizeImage>());
      final resized = imageWidget.image as ResizeImage;
      expect(resized.width, equals(360));
      expect(resized.height, isNull);
      expect(imageWidget.gaplessPlayback, isTrue);
    });

    testWidgets('MasonryClosetGrid renders 50 items with RepaintBoundary and scrolls smoothly', (tester) async {
      final pngBytes = _makeRgbaPng(120, 160);
      final savedPath = await fileManager.saveCleanImageFromBase64(base64Encode(pngBytes));
      final items = List.generate(
        50,
        (i) => ClothesItem(
          clothesId: i + 1,
          imagePath: savedPath,
          cleanImagePath: savedPath,
          category: i.isEven ? '상의' : '하의',
          subCategory: '아이템 #$i',
          color: 'Blue',
          colorHex: '#2864C8',
          season: '사계절',
          createdAt: DateTime.utc(2026, 11, 25),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: MasonryClosetGrid(
              items: items,
              fileManager: fileManager,
              onItemTap: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(RepaintBoundary), findsWidgets);
      await tester.drag(find.byKey(const ValueKey('masonry_closet_scroll_view')), const Offset(0, -1200));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('W9-03: Offline & Network Failure Resilience E2E', () {
    late Directory tempDir;
    late DatabaseHelper dbHelper;
    late LocalFileManager fileManager;
    late ClothesDao clothesDao;
    late OutfitDao outfitDao;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('w9_offline_e2e_');
      dbHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'offline.db'),
      );
      await dbHelper.database;
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(tempDir.path, 'docs'))..createSync(recursive: true),
      );
      await fileManager.init();
      clothesDao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
      outfitDao = OutfitDao(dbHelper: dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('ClothesAddScreen falls back to manual mode on network failure and saves locally for offline recommendation', (tester) async {
      final photoFile = File(p.join(tempDir.path, 'offline_top.png'))
        ..writeAsBytesSync(_makeRgbaPng(120, 120));

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: true);
      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: true);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closetProvider.overrideWith((_) => closetNotifier),
            outfitProvider.overrideWith((_) => outfitNotifier),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: ClothesAddScreen(
              api: _OfflineApiService(),
              fileManager: fileManager,
              initialPhoto: photoFile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Network failure falls back to manual mode
      expect(find.text('수동 등록 모드'), findsOneWidget);

      // Select category manually via dropdown and save locally
      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>).first);
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('상의').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('chip_Navy')));
      await tester.tap(find.byKey(const ValueKey('chip_Navy')));
      await tester.pumpAndSettle();

      // Dismiss error SnackBar before scrolling/tapping bottom save button
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('내 옷장에 등록하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('내 옷장에 등록하기'));
      await tester.pumpAndSettle();

      final savedClothes = await clothesDao.getAll();
      expect(savedClothes, hasLength(1));
      expect(savedClothes.single.cleanImagePath, isNull);
      expect(savedClothes.single.color, equals('Navy'));

      // Add offline bottom and verify offline recommendation engine + offline outfit saving
      await clothesDao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: savedClothes.single.imagePath,
          category: '하의',
          subCategory: '치노 팬츠',
          color: 'Beige',
          colorHex: '#E1CDAA',
          season: '사계절',
          createdAt: DateTime.utc(2026, 11, 25),
        ),
      );

      final recNotifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        loadImmediately: false,
      );
      await recNotifier.setManualTemperature(18.0);
      expect(recNotifier.state.todayResult?.hasRecommendations, isTrue);

      final offlineOutfitOk = await outfitNotifier.saveOutfitTyped(
        name: '오프라인 코디',
        items: [
          OutfitItemInput(clothesId: savedClothes.single.clothesId, layerRole: 'top'),
        ],
        weather: null,
      );
      expect(offlineOutfitOk, isTrue);
      final outfits = await outfitDao.getAllOutfits();
      expect(outfits, hasLength(1));
      expect(outfits.single.weather, isNull);
    });
  });
}
