import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/models/clothes_item.dart';

void main() {
  group('Week 3: ClothesDao & Local Clothes CRUD Unit Tests', () {
    test('ClothesItem model handles relative local sandbox paths properly', () {
      final now = DateTime.now();
      final item = ClothesItem(
        clothesId: 42,
        imagePath: 'clothes/orig_1728000000_abc12345.jpg',
        cleanImagePath: 'clothes/clean_1728000000_abc12345.png',
        category: '상의',
        subCategory: '오버핏 맨투맨',
        color: 'Navy',
        colorHex: '#141E46',
        season: '봄, 가을',
        material: '코튼 100%',
        pattern: '무지',
        styleTags: '스트릿, 캐주얼',
        createdAt: now,
      );

      expect(item.displayImageUrl, equals('clothes/clean_1728000000_abc12345.png'));

      final map = item.toMap();
      expect(map['clothes_id'], equals(42));
      expect(map['image_path'], equals('clothes/orig_1728000000_abc12345.jpg'));
      expect(map['clean_image_path'], equals('clothes/clean_1728000000_abc12345.png'));
      expect(map['category'], equals('상의'));
      expect(map['sub_category'], equals('오버핏 맨투맨'));
      expect(map['color'], equals('Navy'));
      expect(map['color_hex'], equals('#141E46'));

      final restored = ClothesItem.fromMap(map);
      expect(restored.clothesId, equals(42));
      expect(restored.subCategory, equals('오버핏 맨투맨'));
      expect(restored.colorHex, equals('#141E46'));
      expect(restored.cleanImagePath, equals(item.cleanImagePath));
      expect(restored.displayImageUrl, equals(item.displayImageUrl));
    });

    test('ClothesItem fallbacks to imagePath when cleanImagePath is null', () {
      final item = ClothesItem(
        clothesId: 99,
        imagePath: 'clothes/orig_offline_photo.jpg',
        cleanImagePath: null,
        category: '하의',
        createdAt: DateTime.now(),
      );

      expect(item.cleanImagePath, isNull);
      expect(item.displayImageUrl, equals('clothes/orig_offline_photo.jpg'));
    });

    test('LocalFileManager constants and path specifications', () {
      expect(LocalFileManager.clothesDirName, equals('clothes'));
    });

    test('ClothesDao table and schema name confirmation', () {
      expect(ClothesDao.tableName, equals('clothes'));
    });
  });
}
