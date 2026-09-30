import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/models/clothes_item.dart';

void main() {
  group('DatabaseHelper & ClothesItem SQLite Serialization Tests', () {
    test('ClothesItem toMap and fromMap matches ERD v2.0 schema', () {
      final now = DateTime.now();
      final item = ClothesItem(
        clothesId: 1,
        imagePath: 'clothes/orig_12345.jpg',
        cleanImagePath: 'clothes/clean_12345.png',
        category: '상의',
        subCategory: '셔츠',
        color: 'Sky Blue',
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
      expect(map['color'], equals('Sky Blue'));
      expect(map['season'], equals('봄, 가을'));

      final restored = ClothesItem.fromMap(map);
      expect(restored.clothesId, equals(item.clothesId));
      expect(restored.imagePath, equals(item.imagePath));
      expect(restored.cleanImagePath, equals(item.cleanImagePath));
      expect(restored.category, equals(item.category));
      expect(restored.color, equals(item.color));
    });

    test('DatabaseHelper configuration and constants', () {
      expect(DatabaseHelper.dbName, equals('smart_closet.db'));
      expect(DatabaseHelper.dbVersion, equals(1));
    });
  });
}
