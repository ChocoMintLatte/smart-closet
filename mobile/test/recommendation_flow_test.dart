import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/closet_screen.dart';
import 'package:smart_closet/screens/home_screen.dart';

class FlowTestClothesDao extends ClothesDao {
  List<ClothesItem> items;

  FlowTestClothesDao({List<ClothesItem>? initialItems})
      : items = initialItems ?? [];

  @override
  Future<List<ClothesItem>> getAll({
    String? category,
    String? season,
    String? color,
  }) async {
    if (category != null && category.isNotEmpty && category != '전체') {
      return items.where((i) => i.category == category).toList();
    }
    return List.from(items);
  }

  @override
  Future<int> insert(ClothesItem item) async {
    items.add(item);
    return item.clothesId;
  }

  @override
  Future<int> delete(int clothesId) async {
    final before = items.length;
    items.removeWhere((i) => i.clothesId == clothesId);
    return before - items.length;
  }
}

class FlowTestOutfitDao extends OutfitDao {
  List<Outfit> outfits;

  FlowTestOutfitDao({List<Outfit>? initialOutfits})
      : outfits = initialOutfits ?? [];

  @override
  Future<List<Outfit>> getAllOutfits() async {
    return List.from(outfits);
  }
}

ClothesItem makeItem({
  required int id,
  required String category,
  required String subCategory,
  String? colorHex,
  String? color,
  String? season,
}) {
  return ClothesItem(
    clothesId: id,
    category: category,
    subCategory: subCategory,
    imagePath: 'uploads/clothes_$id.png',
    colorHex: colorHex,
    color: color,
    season: season,
    createdAt: DateTime(2026, 11, 1, 10, 0),
  );
}

void main() {
  late FlowTestClothesDao clothesDao;
  late FlowTestOutfitDao outfitDao;
  final fixedClock = DateTime(2026, 11, 4, 12, 0, 0);

  setUp(() {
    clothesDao = FlowTestClothesDao(initialItems: [
      makeItem(
        id: 1,
        category: '상의',
        subCategory: '린넨 셔츠',
        colorHex: '#141E46',
        color: 'Navy',
        season: '여름',
      ),
      makeItem(
        id: 2,
        category: '상의',
        subCategory: '화이트 셔츠',
        colorHex: '#F5F5F5',
        color: 'White',
        season: '사계절',
      ),
      makeItem(
        id: 3,
        category: '하의',
        subCategory: '슬랙스',
        colorHex: '#1E1E1E',
        color: 'Black',
        season: '사계절',
      ),
      makeItem(
        id: 4,
        category: '아우터',
        subCategory: '블레이저',
        colorHex: '#141E46',
        color: 'Navy',
        season: '봄, 가을',
      ),
    ]);

    outfitDao = FlowTestOutfitDao(initialOutfits: []);
  });

  Widget createTestWidget({required Widget child}) {
    return ProviderScope(
      overrides: [
        clothesDaoProvider.overrideWithValue(clothesDao),
        outfitDaoProvider.overrideWithValue(outfitDao),
        weatherProvider.overrideWith(
          (ref) => WeatherNotifier(
            loadImmediately: false,
            clock: () => fixedClock,
          ),
        ),
        closetProvider.overrideWith(
          (ref) => ClosetNotifier(dao: clothesDao, loadImmediately: true),
        ),
        outfitProvider.overrideWith(
          (ref) => OutfitNotifier(dao: outfitDao, loadImmediately: false),
        ),
      ],
      child: MaterialApp(
        home: child,
      ),
    );
  }

  Future<void> pumpAsyncSettle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  void setTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('HomeScreen Recommendation Flows', () {
    testWidgets(
        'Renders Top recommendation cards with score breakdown and items',
        (tester) async {
      await tester.pumpWidget(createTestWidget(child: const HomeScreen()));
      await pumpAsyncSettle(tester);

      // Recommendation section title
      expect(find.text("오늘 날씨 맞춤 추천 코디"), findsOneWidget);

      // Top cards are rendered
      expect(
          find.byKey(const ValueKey('recommendation_card_0')), findsOneWidget);
      expect(find.text("Top 1"), findsOneWidget);

      // Score breakdown contribution format: 기온 X/40 · 색상 Y/40 · 선호 Z/20
      expect(find.textContaining('기온'), findsWidgets);


      expect(find.textContaining('/40 · 선호'), findsWidgets);

      // Items names are rendered
      expect(find.text('린넨 셔츠'), findsWidgets);
      expect(find.text('슬랙스'), findsWidgets);
    });

    testWidgets(
        'Insufficient clothes displays message and required category badges',
        (tester) async {
      // Keep only bottoms
      clothesDao.items = [
        makeItem(
          id: 10,
          category: '하의',
          subCategory: '슬랙스',
          colorHex: '#1E1E1E',
          color: 'Black',
          season: '사계절',
        ),
      ];

      await tester.pumpWidget(createTestWidget(child: const HomeScreen()));
      await pumpAsyncSettle(tester);

      expect(
        find.byKey(const ValueKey('insufficient_recommendations_container')),
        findsOneWidget,
      );
      expect(
        find.text('추천을 위해 상의가 각각 1벌 이상 필요합니다.'),
        findsOneWidget,
      );
      expect(find.text('상의 필요'), findsOneWidget);
    });

    testWidgets(
        'Manual temperature dialog flow and useCurrentWeather revert flow',
        (tester) async {
      setTallScreen(tester);
      await tester.pumpWidget(createTestWidget(child: const HomeScreen()));
      await pumpAsyncSettle(tester);

      // Initially no weather: source badge is "기온 미반영"
      final badgeFinder =
          find.byKey(const ValueKey('temperature_source_badge'));
      expect(
        find.descendant(of: badgeFinder, matching: find.text("기온 미반영")),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('use_current_weather_button')),
          findsNothing);

      // Tap "기온 직접 입력" button
      await tester.tap(find.byKey(const ValueKey('manual_temp_button')));
      await pumpAsyncSettle(tester);

      // Dialog opens
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text("기온 직접 입력"),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('manual_temp_input_field')),
          findsOneWidget);

      // Enter temperature 24.5°C
      await tester.enterText(
        find.byKey(const ValueKey('manual_temp_input_field')),
        '24.5',
      );
      await tester.tap(find.byKey(const ValueKey('manual_temp_submit_button')));
      await pumpAsyncSettle(tester);

      // Temperature source badge updates to "입력 기온 기준"
      expect(
        find.descendant(of: badgeFinder, matching: find.text("입력 기온 기준")),
        findsOneWidget,
      );

      // "현재 날씨 사용" button appears
      expect(find.byKey(const ValueKey('use_current_weather_button')),
          findsOneWidget);

      // Tap "현재 날씨 사용"
      await tester
          .tap(find.byKey(const ValueKey('use_current_weather_button')));
      await pumpAsyncSettle(tester);

      // Reverts back to "기온 미반영"
      expect(
        find.descendant(of: badgeFinder, matching: find.text("기온 미반영")),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('use_current_weather_button')),
          findsNothing);
    });
  });

  group('ClosetScreen Pairing Recommendation Flows', () {
    testWidgets(
        'Opens pairing bottom sheet from item detail and displays compatible pair items',
        (tester) async {
      setTallScreen(tester);
      await tester.pumpWidget(createTestWidget(child: const ClosetScreen()));
      await pumpAsyncSettle(tester);

      // Tap on the first cloth card (린넨 셔츠, 상의)
      final linenFinder = find.text('린넨 셔츠');
      await tester.ensureVisible(linenFinder.first);
      await tester.tap(linenFinder.first);
      await pumpAsyncSettle(tester);

      // Item detail sheet is open, shows "페어링 추천 보기"
      expect(find.byKey(const ValueKey('view_pairing_recommendations_button')),
          findsOneWidget);

      // Tap "페어링 추천 보기"
      await tester.tap(
          find.byKey(const ValueKey('view_pairing_recommendations_button')));
      await pumpAsyncSettle(tester);

      // Pairing bottom sheet opens
      expect(find.textContaining('기준 의류 • 상의'), findsOneWidget);
      expect(find.textContaining('어울리는 페어링 추천'), findsOneWidget);

      // Compatible items (슬랙스 [하의], 블레이저 [아우터]) are displayed
      expect(find.textContaining('/40 · 색상'), findsWidgets);
      expect(find.byKey(const ValueKey('pair_item_3')), findsOneWidget); // 슬랙스
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ClosetScreen)),
      );
      final recommendation = container.read(recommendationProvider.notifier);
      await recommendation.setManualTemperature(25);
      await pumpAsyncSettle(tester);
      expect(find.textContaining('기준 의류 • 상의 • 입력 기온 기준'), findsOneWidget);
      clothesDao.items.removeWhere((item) => item.clothesId == 3);
      await recommendation.refreshRecommendations();
      await pumpAsyncSettle(tester);
      expect(find.byKey(const ValueKey('pair_item_3')), findsNothing);
      clothesDao.items.removeWhere((item) => item.clothesId == 1);
      await recommendation.refreshRecommendations();
      await pumpAsyncSettle(tester);
      expect(find.text('기준 의류가 삭제되었거나 추천이 종료되었습니다.'), findsOneWidget);
      Navigator.of(tester.element(find.text('기준 의류가 삭제되었거나 추천이 종료되었습니다.')))
          .pop();
      await pumpAsyncSettle(tester);
      expect(
          container.read(recommendationProvider).activePairingTargetId, isNull);

    });

    testWidgets(
        'Displays unsupportedCategory notice when pairing non-clothing category item',
        (tester) async {
      setTallScreen(tester);
      clothesDao.items = [
        makeItem(
          id: 50,
          category: '신발',
          subCategory: '로퍼',
          colorHex: '#1E1E1E',
          color: 'Black',
          season: '사계절',
        ),
      ];

      await tester.pumpWidget(createTestWidget(child: const ClosetScreen()));
      await pumpAsyncSettle(tester);

      // Tap on the shoes item
      final loaferFinder = find.text('로퍼');
      await tester.tap(loaferFinder.first);
      await pumpAsyncSettle(tester);

      expect(find.byKey(const ValueKey('view_pairing_recommendations_button')),
          findsOneWidget);
      await tester.tap(
          find.byKey(const ValueKey('view_pairing_recommendations_button')));
      await pumpAsyncSettle(tester);

      // Verify unsupported category message
      expect(
        find.textContaining('현재 1:1 페어링 추천은 상의, 하의, 아우터 카테고리에 대해 지원합니다.'),
        findsOneWidget,
      );
    });
  });
}

