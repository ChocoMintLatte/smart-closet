import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/models/clothes_item.dart';

void main() {
  group('DatabaseHelper & ClothesItem SQLite Serialization Tests', () {
    test('ClothesItem toMap and fromMap matches ERD v2.0 schema with color_hex', () {
      final now = DateTime.now();
      final item = ClothesItem(
        clothesId: 1,
        imagePath: 'clothes/orig_12345.jpg',
        cleanImagePath: 'clothes/clean_12345.png',
        category: '상의',
        subCategory: '셔츠',
        color: 'Blue',
        colorHex: '#2864C8',
        season: '봄, 가을',
        material: '면',
        pattern: '단색',
        styleTags: '미니멀,캐주얼',
        createdAt: now,
      );

      final map = item.toMap();

      expect(map['clothes_id'], equals(1));
      expect(map['image_path'], equals('clothes/orig_12345.jpg'));
      expect(map['clean_image_path'], equals('clothes/clean_12345.png'));
      expect(map['category'], equals('상의'));
      expect(map['color'], equals('Blue'));
      expect(map['color_hex'], equals('#2864C8'));
      expect(map['season'], equals('봄, 가을'));

      final restored = ClothesItem.fromMap(map);
      expect(restored.clothesId, equals(item.clothesId));
      expect(restored.imagePath, equals(item.imagePath));
      expect(restored.cleanImagePath, equals(item.cleanImagePath));
      expect(restored.category, equals(item.category));
      expect(restored.color, equals(item.color));
      expect(restored.colorHex, equals(item.colorHex));
    });

    test('ClothesItem handles null color_hex from legacy v1 rows', () {
      final legacyMap = {
        'clothes_id': 2,
        'image_path': 'clothes/orig_legacy.jpg',
        'category': '하의',
        'color': 'Black',
        // 'color_hex' omitted
        'created_at': DateTime.now().toIso8601String(),
      };

      final restored = ClothesItem.fromMap(legacyMap);
      expect(restored.color, equals('Black'));
      expect(restored.colorHex, isNull);
    });

    test('DatabaseHelper configuration and constants', () {
      expect(DatabaseHelper.dbName, equals('smart_closet.db'));
      expect(DatabaseHelper.dbVersion, equals(2));
    });

    test('v1 to v2 SQLite onUpgrade preserves data and adds color_hex', () async {
      sqfliteFfiInit();
      final factory = databaseFactoryFfi;
      final tempDir = await Directory.systemTemp.createTemp('schema_upgrade_test_');
      final dbPath = p.join(tempDir.path, 'upgrade_test.db');

      try {
        // 1. Create a v1 database directly on disk
        final dbV1 = await factory.openDatabase(
          dbPath,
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

        // Insert sample v1 row
        await dbV1.insert('clothes', {
          'image_path': 'clothes/orig_v1.jpg',
          'category': '상의',
          'color': 'Navy',
          'created_at': DateTime.now().toIso8601String(),
        });
        await dbV1.close();

        // 2. Open via DatabaseHelper.forDatabase (triggers onUpgrade to v2)
        final helper = DatabaseHelper.forDatabase(factory: factory, path: dbPath);
        final dbV2 = await helper.database;

        // Check column exists
        final tableInfo = await dbV2.rawQuery("PRAGMA table_info('clothes');");
        final colNames = tableInfo.map((c) => c['name'] as String).toList();
        expect(colNames.contains('color_hex'), isTrue);

        // Check existing row preserved with null color_hex
        final rows = await dbV2.query('clothes');
        expect(rows.length, equals(1));
        expect(rows.first['color'], equals('Navy'));
        expect(rows.first['color_hex'], isNull);

        // Insert new v2 row with color_hex
        await dbV2.insert('clothes', {
          'image_path': 'clothes/orig_v2.jpg',
          'category': '하의',
          'color': 'Blue',
          'color_hex': '#2864C8',
          'created_at': DateTime.now().toIso8601String(),
        });

        final updatedRows = await dbV2.query('clothes', orderBy: 'clothes_id ASC');
        expect(updatedRows.length, equals(2));
        expect(updatedRows[1]['color_hex'], equals('#2864C8'));

        await helper.close();
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
