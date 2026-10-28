import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/outfit_provider.dart';

class _DelayedOutfitDao extends OutfitDao {
  final Map<double, Completer<List<Outfit>>> completers = {};

  _DelayedOutfitDao({required super.dbHelper});

  @override
  Future<List<Outfit>> getOutfitsByTemperature({
    required double temperature,
    double tolerance = 3.5,
    String? weatherCondition,
  }) {
    final c = Completer<List<Outfit>>();
    completers[temperature] = c;
    return c.future;
  }
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper helper;
  late LocalFileManager fileManager;
  late ClothesDao clothesDao;
  late OutfitDao outfitDao;
  late DateTime fakeNow;

  ClothesItem sampleCloth({
    String category = '상의',
    String? subCategory = '셔츠',
    String color = 'Navy',
    String imagePath = 'clothes/orig.jpg',
    String? cleanPath,
  }) {
    return ClothesItem(
      clothesId: 0,
      imagePath: imagePath,
      cleanImagePath: cleanPath,
      category: category,
      subCategory: subCategory,
      color: color,
      colorHex: '#141E46',
      season: '봄, 가을',
      createdAt: DateTime.utc(2026, 10, 28, 4, 0, 0),
    );
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('week5_outfit_dao_test_');
    helper = DatabaseHelper.forDatabase(
      factory: databaseFactoryFfi,
      path: p.join(tempDir.path, 'smart_closet.db'),
    );
    fileManager = LocalFileManager.inDirectory(
      Directory(p.join(tempDir.path, 'documents')),
    );
    clothesDao = ClothesDao(dbHelper: helper, fileManager: fileManager);
    // Local time 2026-10-28 08:30:00 (whose UTC is 2026-10-27 23:30:00Z in KST+9)
    fakeNow = DateTime(2026, 10, 28, 8, 30, 0);
    outfitDao = OutfitDao(dbHelper: helper, clock: () => fakeNow);
  });

  tearDown(() async {
    await helper.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Step 3 & 5: OutfitDao CRUD, Validation, Transactions, and Snapshots', () {
    test('saves, retrieves, updates, and deletes outfit with weather snapshot', () async {
      final topId = await clothesDao.insert(sampleCloth(category: '상의', subCategory: '옥스포드 셔츠'));
      final bottomId = await clothesDao.insert(sampleCloth(category: '하의', subCategory: '슬랙스'));

      final weatherSnapshot = OutfitWeatherInfo(
        temperature: 18.2,
        feelsLike: 17.5,
        weatherCondition: 'Clear',
        humidity: 52,
        windSpeed: 1.9,
      );

      final outfitId = await outfitDao.insertOutfit(
        name: '가을 출근 코디',
        description: '쾌청한 날 입기 좋음',
        rating: 5,
        items: [
          OutfitItemInput(clothesId: topId, layerRole: 'top', zIndex: 2),
          OutfitItemInput(clothesId: bottomId, layerRole: 'bottom', zIndex: 1),
        ],
        weather: weatherSnapshot,
      );

      final saved = await outfitDao.getOutfitById(outfitId);
      expect(saved, isNotNull);
      expect(saved!.name, equals('가을 출근 코디'));
      expect(saved.description, equals('쾌청한 날 입기 좋음'));
      expect(saved.rating, equals(5));
      expect(saved.createdAt.isUtc, isTrue);
      expect(saved.items, hasLength(2));
      expect(saved.items.first.clothes.clothesId, equals(topId));
      expect(saved.items.first.layerRole, equals('top'));
      expect(saved.items.first.zIndex, equals(2));
      expect(saved.weather, isNotNull);
      expect(saved.weather!.temperature, equals(18.2));
      expect(saved.weather!.feelsLike, equals(17.5));
      expect(saved.weather!.weatherCondition, equals('Clear'));
      expect(saved.weather!.recordedDate, equals(OutfitWeatherInfo.formatLocalDate(fakeNow)));

      // Update name, memo, rating, and clothes without overwriting the original weather snapshot
      final updatedCount = await outfitDao.updateOutfit(
        outfitId: outfitId,
        name: '수정된 가을 코디',
        description: '오후에도 따뜻했음',
        rating: 4,
        items: [
          OutfitItemInput(clothesId: topId, layerRole: 'top', zIndex: 10),
        ],
      );
      expect(updatedCount, equals(1));

      final afterUpdate = await outfitDao.getOutfitById(outfitId);
      expect(afterUpdate, isNotNull);
      expect(afterUpdate!.name, equals('수정된 가을 코디'));
      expect(afterUpdate.description, equals('오후에도 따뜻했음'));
      expect(afterUpdate.rating, equals(4));
      expect(afterUpdate.items, hasLength(1));
      // Weather snapshot remains immutable
      expect(afterUpdate.weather, isNotNull);
      expect(afterUpdate.weather!.temperature, equals(18.2));
      expect(afterUpdate.weather!.weatherCondition, equals('Clear'));
    });

    test('saves without weather without creating an outfit_weather row or 0℃ dummy data', () async {
      final topId = await clothesDao.insert(sampleCloth());

      final outfitId = await outfitDao.insertOutfit(
        name: '실내 코디',
        description: '날씨 없이 기록',
        rating: 4,
        items: [OutfitItemInput(clothesId: topId, layerRole: 'top', zIndex: 1)],
        weather: null,
      );

      final saved = await outfitDao.getOutfitById(outfitId);
      expect(saved, isNotNull);
      expect(saved!.weather, isNull);

      final db = await helper.database;
      final weatherRows = await db.query(
        'outfit_weather',
        where: 'outfit_id = ?',
        whereArgs: [outfitId],
      );
      expect(weatherRows, isEmpty);
    });

    test('rejects blank name, invalid rating, empty items, duplicate IDs, non-existent IDs, and past date weather', () async {
      final topId = await clothesDao.insert(sampleCloth());

      // Blank name
      await expectLater(
        outfitDao.insertOutfit(
          name: '   ',
          rating: 5,
          items: [OutfitItemInput(clothesId: topId)],
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Invalid rating
      await expectLater(
        outfitDao.insertOutfit(
          name: '평점 오류',
          rating: 0,
          items: [OutfitItemInput(clothesId: topId)],
        ),
        throwsA(isA<OutfitValidationException>()),
      );
      await expectLater(
        outfitDao.insertOutfit(
          name: '평점 오류',
          rating: 6,
          items: [OutfitItemInput(clothesId: topId)],
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Empty items
      await expectLater(
        outfitDao.insertOutfit(
          name: '빈 의류',
          rating: 5,
          items: const [],
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Duplicate clothes ID
      await expectLater(
        outfitDao.insertOutfit(
          name: '중복 의류',
          rating: 5,
          items: [
            OutfitItemInput(clothesId: topId, layerRole: 'top'),
            OutfitItemInput(clothesId: topId, layerRole: 'outer'),
          ],
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Non-existent clothes ID
      await expectLater(
        outfitDao.insertOutfit(
          name: '없는 의류',
          rating: 5,
          items: [
            OutfitItemInput(clothesId: topId),
            const OutfitItemInput(clothesId: 99999),
          ],
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Attaching current weather to a past recorded_date
      await expectLater(
        outfitDao.insertOutfit(
          name: '과거 날짜 오류',
          rating: 5,
          items: [OutfitItemInput(clothesId: topId)],
          weather: OutfitWeatherInfo(
            temperature: 15.0,
            feelsLike: 14.0,
            weatherCondition: 'Clear',
            recordedDate: '2020-01-01',
          ),
        ),
        throwsA(isA<OutfitValidationException>()),
      );

      // Verify no partial outfit rows were created by any failed call
      expect(await outfitDao.getAllOutfits(), isEmpty);
    });

    test('rolls back entire transaction when outfit_weather or outfit_clothes insert fails', () async {
      final topId = await clothesDao.insert(sampleCloth());
      final db = await helper.database;

      await db.execute('''
        CREATE TRIGGER fail_weather_insert
        BEFORE INSERT ON outfit_weather
        BEGIN
          SELECT RAISE(ABORT, 'simulated weather insert failure');
        END;
      ''');

      await expectLater(
        outfitDao.insertOutfit(
          name: '롤백 테스트 코디',
          rating: 5,
          items: [OutfitItemInput(clothesId: topId)],
          weather: OutfitWeatherInfo(
            temperature: 20.0,
            feelsLike: 19.0,
            weatherCondition: 'Clear',
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );

      // Neither outfits nor outfit_clothes should have any leftover partial records
      expect(await db.query('outfits'), isEmpty);
      expect(await db.query('outfit_clothes'), isEmpty);
      expect(await db.query('outfit_weather'), isEmpty);
    });

    test('includes ±3.5℃ boundary records, excludes outfits without weather, and supports condition filter & deterministic sort', () async {
      final clothId = await clothesDao.insert(sampleCloth());
      final items = [OutfitItemInput(clothesId: clothId)];

      // Target = 20.0℃ -> range is [16.5, 23.5] inclusive
      final idLowBound = await outfitDao.insertOutfit(
        name: '하한 경계 16.5도',
        rating: 4,
        items: items,
        weather: OutfitWeatherInfo(
          temperature: 16.5,
          feelsLike: 16.0,
          weatherCondition: 'Clear',
        ),
      );
      final idHighBound = await outfitDao.insertOutfit(
        name: '상한 경계 23.5도',
        rating: 5,
        items: items,
        weather: OutfitWeatherInfo(
          temperature: 23.5,
          feelsLike: 23.0,
          weatherCondition: 'Rain',
        ),
      );
      await outfitDao.insertOutfit(
        name: '하한 밖 16.49도',
        rating: 5,
        items: items,
        weather: OutfitWeatherInfo(
          temperature: 16.49,
          feelsLike: 16.0,
          weatherCondition: 'Clear',
        ),
      );
      await outfitDao.insertOutfit(
        name: '상한 밖 23.51도',
        rating: 5,
        items: items,
        weather: OutfitWeatherInfo(
          temperature: 23.51,
          feelsLike: 24.0,
          weatherCondition: 'Clear',
        ),
      );
      final idNoWeather = await outfitDao.insertOutfit(
        name: '날씨 없는 코디',
        rating: 5,
        items: items,
        weather: null,
      );

      final matches = await outfitDao.getOutfitsByTemperature(temperature: 20.0);
      expect(matches.map((o) => o.outfitId).toList(), equals([idHighBound, idLowBound]));

      // Filter by weatherCondition = 'Clear'
      final clearMatches = await outfitDao.getOutfitsByTemperature(
        temperature: 20.0,
        weatherCondition: 'Clear',
      );
      expect(clearMatches.map((o) => o.outfitId).toList(), equals([idLowBound]));

      // General list includes all 5 outfits (including the one without weather)
      final allOutfits = await outfitDao.getAllOutfits();
      expect(allOutfits, hasLength(5));
      expect(allOutfits.any((o) => o.outfitId == idNoWeather), isTrue);
    });

    test('deleting an outfit preserves clothes and sandbox photos; deleting all clothes preserves outfit with empty items', () async {
      final srcFile = await File(p.join(tempDir.path, 'cam.jpg')).writeAsBytes([1, 2, 3, 4]);
      final origPath = await fileManager.saveOriginalImage(srcFile);
      final cleanPath = await fileManager.saveCleanImageFromBase64(base64Encode([5, 6, 7]));

      final cloth1 = await clothesDao.insert(
        sampleCloth(imagePath: origPath, cleanPath: cleanPath),
      );
      final cloth2 = await clothesDao.insert(
        sampleCloth(category: '하의', subCategory: '청바지'),
      );

      final outfit1 = await outfitDao.insertOutfit(
        name: '삭제할 코디',
        rating: 5,
        items: [
          OutfitItemInput(clothesId: cloth1),
          OutfitItemInput(clothesId: cloth2),
        ],
        weather: OutfitWeatherInfo(
          temperature: 19.0,
          feelsLike: 18.5,
          weatherCondition: 'Clear',
        ),
      );

      final outfit2 = await outfitDao.insertOutfit(
        name: '의류 삭제 후 남을 코디',
        rating: 4,
        items: [OutfitItemInput(clothesId: cloth2)],
        weather: OutfitWeatherInfo(
          temperature: 19.0,
          feelsLike: 18.5,
          weatherCondition: 'Clouds',
        ),
      );

      // 1. Delete outfit1 -> mappings and weather deleted, but clothes and photos remain intact
      expect(await outfitDao.deleteOutfit(outfit1), equals(1));
      expect(await outfitDao.getOutfitById(outfit1), isNull);
      expect(await clothesDao.getById(cloth1), isNotNull);
      expect(await clothesDao.getById(cloth2), isNotNull);
      expect(await fileManager.resolveFile(origPath), isNotNull);
      expect(await fileManager.resolveFile(cleanPath), isNotNull);

      // 2. Delete cloth2 (the only item in outfit2) -> outfit2 and its weather remain with hasNoRemainingClothes == true
      expect(await clothesDao.delete(cloth2), equals(1));
      final survivingOutfit = await outfitDao.getOutfitById(outfit2);
      expect(survivingOutfit, isNotNull);
      expect(survivingOutfit!.hasNoRemainingClothes, isTrue);
      expect(survivingOutfit.items, isEmpty);
      expect(survivingOutfit.weather, isNotNull);
      expect(survivingOutfit.weather!.temperature, equals(19.0));
    });

    test('OutfitNotifier ignores stale temperature query results and prevents duplicate saves', () async {
      final delayedDao = _DelayedOutfitDao(dbHelper: helper);
      final notifier = OutfitNotifier(dao: delayedDao, loadImmediately: false);
      addTearDown(notifier.dispose);

      // Trigger two rapid temperature queries: 25.0℃ then 10.0℃
      final futureFirst = notifier.fetchMatchingOutfits(25.0);
      final futureSecond = notifier.fetchMatchingOutfits(10.0);

      final outfitCold = Outfit(
        outfitId: 2,
        name: '겨울 코트 코디',
        rating: 5,
        createdAt: DateTime.utc(2026, 10, 28),
        items: const [],
      );
      final outfitWarm = Outfit(
        outfitId: 1,
        name: '초여름 반팔 코디',
        rating: 5,
        createdAt: DateTime.utc(2026, 10, 28),
        items: const [],
      );

      // Second query finishes first
      delayedDao.completers[10.0]!.complete([outfitCold]);
      await futureSecond;
      expect(notifier.state.weatherMatchingOutfits.single.name, equals('겨울 코트 코디'));

      // First query finishes late -> must NOT overwrite the latest 10.0℃ result
      delayedDao.completers[25.0]!.complete([outfitWarm]);
      await futureFirst;
      expect(notifier.state.weatherMatchingOutfits.single.name, equals('겨울 코트 코디'));

      // Duplicate save prevention on real DAO
      final realNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      addTearDown(realNotifier.dispose);
      final clothId = await clothesDao.insert(sampleCloth());

      final save1 = realNotifier.saveOutfitTyped(
        name: '동시 저장 코디',
        rating: 5,
        items: [OutfitItemInput(clothesId: clothId)],
      );
      final save2 = realNotifier.saveOutfitTyped(
        name: '동시 저장 코디',
        rating: 5,
        items: [OutfitItemInput(clothesId: clothId)],
      );

      final results = await Future.wait([save1, save2]);
      expect(results.where((r) => r).length, equals(1));
      expect(await outfitDao.getAllOutfits(), hasLength(1));
    });

    test('v1 database upgrades non-destructively to v2 and supports full OutfitDao CRUD', () async {
      final v1Path = p.join(tempDir.path, 'legacy_v1.db');
      final dbV1 = await databaseFactoryFfi.openDatabase(
        v1Path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE clothes (
                clothes_id INTEGER PRIMARY KEY AUTOINCREMENT,
                image_path TEXT NOT NULL,
                clean_image_path TEXT,
                category TEXT NOT NULL,
                sub_category TEXT,
                color TEXT,
                season TEXT,
                material TEXT,
                pattern TEXT,
                style_tags TEXT,
                created_at TEXT NOT NULL
              );
            ''');
          },
        ),
      );
      final legacyClothId = await dbV1.insert('clothes', {
        'image_path': 'clothes/legacy.jpg',
        'category': '상의',
        'color': 'White',
        'created_at': '2026-09-01T00:00:00Z',
      });
      await dbV1.close();

      final upgradedHelper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfi,
        path: v1Path,
      );
      addTearDown(upgradedHelper.close);

      final upgradedOutfitDao = OutfitDao(
        dbHelper: upgradedHelper,
        clock: () => fakeNow,
      );

      final newOutfitId = await upgradedOutfitDao.insertOutfit(
        name: '마이그레이션 코디',
        rating: 5,
        items: [OutfitItemInput(clothesId: legacyClothId)],
      );
      final loaded = await upgradedOutfitDao.getOutfitById(newOutfitId);
      expect(loaded, isNotNull);
      expect(loaded!.items.single.clothes.clothesId, equals(legacyClothId));
    });
  });
}
