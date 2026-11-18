import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/constants/app_colors.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/theme/app_theme.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/widgets/cloth_card.dart';
import 'package:smart_closet/widgets/color_palette_selector.dart';
import 'package:smart_closet/widgets/masonry_closet_grid.dart';
import 'package:smart_closet/widgets/tag_chip.dart';
import 'package:smart_closet/widgets/weather_badge.dart';

void main() {
  sqfliteFfiInit();

  group('D1: AppColorTokens and ClothesDao Color Alias Mapping', () {
    late Directory tempDir;
    late DatabaseHelper helper;
    late LocalFileManager fileManager;
    late ClothesDao dao;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('week7_d1_color_test_');
      helper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'd1.db'),
      );
      await helper.database;
      fileManager = LocalFileManager.inDirectory(
        Directory(p.join(tempDir.path, 'docs'))..createSync(recursive: true),
      );
      dao = ClothesDao(dbHelper: helper, fileManager: fileManager);
    });

    tearDown(() async {
      await helper.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('maps canonical 12 palette tokens and Korean labels bidirectionally', () {
      expect(AppColorTokens.palette, hasLength(12));
      final black = AppColorTokens.findByTokenOrAlias('Black');
      expect(black, isNotNull);
      expect(black!.koreanLabel, equals('블랙'));
      expect(black.hex, equals('#1E1E1E'));
      expect(AppColorTokens.findByTokenOrAlias('검정')?.token, equals('Black'));
      expect(AppColorTokens.findByTokenOrAlias('네이비')?.token, equals('Navy'));
      expect(AppColorTokens.displayLabel('Navy', includeToken: true), equals('네이비 (Navy)'));
      expect(AppColorTokens.displayLabel('차콜'), equals('차콜'));
    });

    test('ClothesDao.getAll matches both English tokens and Korean aliases while preserving free-text search', () async {
      await dao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: '',
          category: '상의',
          subCategory: '블랙 티셔츠',
          color: 'Black',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
      );
      await dao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: '',
          category: '하의',
          subCategory: '검정 슬랙스',
          color: '검정',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
      );
      await dao.insert(
        ClothesItem(
          clothesId: 0,
          imagePath: '',
          category: '아우터',
          subCategory: '차콜 코트',
          color: '차콜',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
      );

      final byToken = await dao.getAll(color: 'Black');
      expect(byToken, hasLength(2));

      final byKorean = await dao.getAll(color: '블랙');
      expect(byKorean, hasLength(2));

      final byFreeText = await dao.getAll(color: '차콜');
      expect(byFreeText, hasLength(1));
      expect(byFreeText.single.subCategory, equals('차콜 코트'));
    });
  });

  group('D1: Common Widgets Accessibility, Touch Target >=48dp, and Responsive Layout', () {
    testWidgets('TagChip and ColorPaletteSelector meet >=48dp touch target and expose selection state', (tester) async {
      String? pickedToken;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TagChip(
                    key: const ValueKey('interactive_tag_chip'),
                    label: '상의',
                    isSelected: true,
                    showCheckmark: true,
                    onTap: () {},
                  ),
                  ColorPaletteSelector(
                    selectedColor: 'Navy',
                    selectedHex: '#141E46',
                    allowDeselect: true,
                    showAllChip: true,
                    onSelected: (opt) => pickedToken = opt?.token,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final tagSize = tester.getSize(find.byKey(const ValueKey('interactive_tag_chip')));
      expect(tagSize.height, greaterThanOrEqualTo(48.0));
      expect(tagSize.width, greaterThanOrEqualTo(48.0));

      final navyChip = find.byKey(const ValueKey('chip_Navy'));
      expect(navyChip, findsOneWidget);
      final chipSize = tester.getSize(navyChip);
      expect(chipSize.height, greaterThanOrEqualTo(48.0));

      // Verify both Korean display name and English token are visible
      expect(find.widgetWithText(ChoiceChip, '네이비'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Navy'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chip_Red')));
      await tester.pump();
      expect(pickedToken, equals('Red'));
    });

    testWidgets('MasonryClosetGrid and WeatherBadge render without overflow at 360, 412, 768 widths and 1.0, 1.5 text scales', (tester) async {
      final sampleItems = [
        ClothesItem(
          clothesId: 1,
          imagePath: '',
          category: '원피스',
          subCategory: '롱 플리츠 원피스 이름 아주 긴 테스트',
          color: 'Navy',
          colorHex: '#141E46',
          season: '봄, 가을',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
        ClothesItem(
          clothesId: 2,
          imagePath: '',
          category: '신발',
          subCategory: '화이트 스니커즈',
          color: 'White',
          colorHex: '#F5F5F5',
          season: '사계절',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
        ClothesItem(
          clothesId: 3,
          imagePath: '',
          category: '아우터',
          subCategory: '오버핏 울 더블 코트',
          color: 'Black',
          colorHex: '#1E1E1E',
          season: '겨울',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
        ClothesItem(
          clothesId: 4,
          imagePath: '',
          category: '상의',
          subCategory: '옥스포드 셔츠',
          color: 'Blue',
          colorHex: '#2864C8',
          season: '봄, 가을',
          createdAt: DateTime.utc(2026, 11, 11),
        ),
      ];

      // Variable aspect ratios check
      expect(
        ClothCard.aspectRatioForItem(sampleItems[0]),
        isNot(equals(ClothCard.aspectRatioForItem(sampleItems[1]))),
      );

      for (final width in [360.0, 412.0, 768.0]) {
        for (final scale in [1.0, 1.5]) {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 900),
                textScaler: TextScaler.linear(scale),
              ),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(
                  body: Column(
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: WeatherBadge(
                          temperature: 18.4,
                          weatherCondition: 'Clear',
                          subtitle: '체감 17.2°C • 맑음 및 선선한 바람 불어옴',
                        ),
                      ),
                      Expanded(
                        child: MasonryClosetGrid(
                          items: sampleItems,
                          selectionMode: true,
                          selectedIds: const {1, 3},
                          onItemTap: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: 'No overflow at width=$width, scale=$scale');
          expect(find.byKey(const ValueKey('closet_grid_item_1')), findsOneWidget);
          expect(find.byKey(const ValueKey('closet_grid_item_2')), findsOneWidget);
          expect(find.byKey(const ValueKey('closet_grid_item_3')), findsOneWidget);
          expect(find.byKey(const ValueKey('closet_grid_item_4')), findsOneWidget);

          if (width >= 600) {
            expect(find.byKey(const ValueKey('masonry_column_2')), findsOneWidget);
          } else {
            expect(find.byKey(const ValueKey('masonry_column_2')), findsNothing);
          }
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });
}
