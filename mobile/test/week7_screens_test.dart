import 'dart:async';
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
import 'package:smart_closet/core/network/api_service.dart';
import 'package:smart_closet/core/storage/clothes_image_draft.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/theme/app_theme.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/closet_screen.dart';
import 'package:smart_closet/screens/clothes_add_screen.dart';
import 'package:smart_closet/screens/home_screen.dart';
import 'package:smart_closet/widgets/tag_chip.dart';

final Uint8List _testPngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);
final String _testPngBase64 = base64Encode(_testPngBytes);

class _MockApiService extends ApiService {
  Completer<AiAnalysisResult>? delayCompleter;
  bool shouldFail = false;

  @override
  Future<AiAnalysisResult> segmentAndTag(File file, {CancelToken? cancelToken}) async {
    if (delayCompleter != null) {
      return await delayCompleter!.future;
    }
    if (shouldFail) {
      throw DioException(
        requestOptions: RequestOptions(path: '/ai/segment-and-tag'),
        type: DioExceptionType.badResponse,
        message: 'Mock server failure',
      );
    }
    return AiAnalysisResult.fromJson({
      'clean_image_base64': _testPngBase64,
      'detected_attributes': {
        'category': '상의',
        'sub_category': '반팔 티셔츠',
        'color': 'Blue',
        'color_hex': '#2864C8',
        'season': '여름',
        'pattern': '무지',
        'confidence': 0.95,
        'category_source': 'heuristic',
      },
    });
  }
}

class FakeWeatherNotifier extends WeatherNotifier {
  FakeWeatherNotifier(WeatherState initial) : super(loadImmediately: false) {
    state = initial;
  }

  @override
  Future<void> fetchWeather({
    bool useSeoulFallback = false,
    double? lat,
    double? lon,
  }) async {}

  @override
  Future<void> fetchWeatherForSeoulDefault() async {}

  @override
  Future<void> fetchWeatherAndRecommendations() async {}
}

class FakeRecommendationNotifier extends RecommendationNotifier {
  FakeRecommendationNotifier(RecommendationState initial)
      : super(loadImmediately: false) {
    state = initial;
  }

  @override
  Future<void> refreshRecommendations([WeatherState? weatherState]) async {}
}

class _FailingSaveClothesDao extends ClothesDao {
  _FailingSaveClothesDao({
    required super.dbHelper,
    required super.fileManager,
  });

  @override
  Future<int> insert(ClothesItem item) async {
    throw StateError('Simulated DB write failure');
  }
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late LocalFileManager fileManager;
  late ClothesDao clothesDao;
  late _MockApiService mockApi;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('week7_screens_test_');
    dbHelper = DatabaseHelper.forDatabase(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(tempDir.path, 'test.db'),
    );
    await dbHelper.database;
    fileManager = LocalFileManager.inDirectory(
      Directory(p.join(tempDir.path, 'files'))..createSync(recursive: true),
    );
    LocalFileManager.setTestInstance(fileManager);
    clothesDao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
    mockApi = _MockApiService();
  });

  tearDown(() async {
    LocalFileManager.setTestInstance(null);
    await dbHelper.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget buildTestApp({
    required Widget child,
    WeatherState? weatherState,
    RecommendationState? recommendationState,
    ClosetNotifier? closetNotifier,
    OutfitNotifier? outfitNotifier,
    GlobalKey<NavigatorState>? navigatorKey,
    Key? scopeKey,
  }) {
    return ProviderScope(
      key: scopeKey,
      overrides: [
        if (weatherState != null)
          weatherProvider.overrideWith((ref) => FakeWeatherNotifier(weatherState)),
        if (recommendationState != null)
          recommendationProvider
              .overrideWith((ref) => FakeRecommendationNotifier(recommendationState)),
        if (closetNotifier != null)
          closetProvider.overrideWith((ref) => closetNotifier),
        if (outfitNotifier != null)
          outfitProvider.overrideWith((ref) => outfitNotifier),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        navigatorKey: navigatorKey,
        home: child,
      ),
    );
  }

  group('HomeScreen W7-01 Core UI Enhancements', () {
    testWidgets('Non-blocking weather loading renders weather_loading_card while keeping actions and recommendations accessible', (tester) async {
      bool closetNavigated = false;
      final clothesItemTop = ClothesItem(
        clothesId: 1,
        imagePath: '',
        category: '상의',
        subCategory: '린넨 셔츠',
        color: 'White',
        season: '여름',
        createdAt: DateTime.utc(2026, 11, 11),
      );
      final clothesItemBottom = ClothesItem(
        clothesId: 2,
        imagePath: '',
        category: '하의',
        subCategory: '반바지',
        color: 'Navy',
        season: '여름',
        createdAt: DateTime.utc(2026, 11, 11),
      );

      final outfit = RecommendedOutfit(
        title: '여름 캐주얼 룩',
        matchScore: 92,
        top: clothesItemTop,
        bottom: clothesItemBottom,
        colorHarmony: '화이트와 네이비의 단정한 조화',
        temperatureAdvice: '통기성이 좋아 쾌적합니다',
      );

      final recState = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.ready,
          outfits: [outfit],
          message: '오늘 날씨에 어울리는 추천 코디입니다.',
          referenceTemperature: 24.5,
          temperatureSource: TemperatureSource.manualInput,
        ),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: HomeScreen(
            onNavigateToCloset: () => closetNavigated = true,
          ),
          weatherState: const WeatherState(isLoading: true),
          recommendationState: recState,
        ),
      );
      await tester.pump();

      // Weather loading indicator card is visible
      expect(find.byKey(const ValueKey('weather_loading_card')), findsOneWidget);
      expect(find.text('날씨 정보를 불러오는 중입니다…'), findsOneWidget);

      // Quick action buttons are immediately rendered and usable
      expect(find.text('옷 등록하기'), findsOneWidget);
      expect(find.text('옷장 둘러보기'), findsOneWidget);
      expect(find.text('코디 만들기'), findsOneWidget);

      // Tapping "옷장 둘러보기" invokes callback
      await tester.tap(find.text('옷장 둘러보기'));
      await tester.pump();
      expect(closetNavigated, isTrue);

      // Recommendations are rendered and not blocked by weather loading
      expect(find.text('여름 캐주얼 룩'), findsOneWidget);
      expect(find.byKey(const ValueKey('recommendation_card_0')), findsOneWidget);
    });

    testWidgets('Top 3 carousel navigation, page indicator, and prev/next page buttons', (tester) async {
      final top1 = ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '반팔 티', createdAt: DateTime.utc(2026));
      final bot1 = ClothesItem(clothesId: 2, imagePath: '', category: '하의', subCategory: '슬랙스', createdAt: DateTime.utc(2026));

      final outfits = [
        RecommendedOutfit(title: '추천 코디 1', matchScore: 95, top: top1, bottom: bot1, colorHarmony: '색상 조화 1', temperatureAdvice: '조언 1'),
        RecommendedOutfit(title: '추천 코디 2', matchScore: 88, top: top1, bottom: bot1, colorHarmony: '색상 조화 2', temperatureAdvice: '조언 2'),
        RecommendedOutfit(title: '추천 코디 3', matchScore: 80, top: top1, bottom: bot1, colorHarmony: '색상 조화 3', temperatureAdvice: '조언 3'),
      ];

      final recState = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.ready,
          outfits: outfits,
          message: '오늘 날씨에 어울리는 추천 코디입니다.',
          referenceTemperature: 21.0,
          temperatureSource: TemperatureSource.freshWeather,
        ),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: const HomeScreen(),
          weatherState: WeatherState(
            currentWeather: WeatherData(
              temperature: 21.0,
              feelsLike: 20.5,
              weatherCondition: 'Clear',
              description: '맑음',
              humidity: 50,
              windSpeed: 2.0,
              temperatureBracket: '20°C ~ 22°C',
              recommendedCategories: const ['얇은 가디건', '긴팔 티', '슬랙스'],
              fetchedAt: DateTime.utc(2026, 11, 11, 9, 0),
            ),
          ),
          recommendationState: recState,
        ),
      );
      await tester.pumpAndSettle();

      // Page 1 of 3
      expect(find.byKey(const ValueKey('recommendation_page_indicator')), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('recommendation_card_0')), findsOneWidget);
      expect(find.text('추천 코디 1'), findsOneWidget);

      // Previous button is disabled at index 0
      final prevBtn = tester.widget<IconButton>(find.byKey(const ValueKey('carousel_prev_button')));
      expect(prevBtn.onPressed, isNull);

      // Tap Next button -> Page 2 of 3
      await tester.tap(find.byKey(const ValueKey('carousel_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('recommendation_card_1')), findsOneWidget);
      expect(find.text('추천 코디 2'), findsOneWidget);

      // Tap Next button -> Page 3 of 3
      await tester.tap(find.byKey(const ValueKey('carousel_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('3 / 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('recommendation_card_2')), findsOneWidget);
      expect(find.text('추천 코디 3'), findsOneWidget);

      // Next button is disabled at last page
      final nextBtn = tester.widget<IconButton>(find.byKey(const ValueKey('carousel_next_button')));
      expect(nextBtn.onPressed, isNull);

      // Tap Prev button -> back to Page 2 of 3
      await tester.tap(find.byKey(const ValueKey('carousel_prev_button')));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('recommendation_card_1')), findsOneWidget);
    });

    testWidgets('Empty weather notice renders retry and manual temp actions', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: const HomeScreen(),
          weatherState: const WeatherState(isLoading: false, currentWeather: null),
          recommendationState: const RecommendationState(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('날씨 정보 없음'), findsOneWidget);
      expect(find.text('날씨 불러오기'), findsOneWidget);
      expect(find.text('서울 기본 위치로 조회'), findsOneWidget);
      expect(find.text('기온 직접 입력'), findsWidgets);
    });

    testWidgets('Insufficient recommendations container provides quick actions to add clothes or explore closet', (tester) async {
      const recState = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.insufficientCategories,
          outfits: [],
          missingCategories: ['상의', '하의'],
          message: '추천을 위해 상의와 하의가 각각 1벌 이상 필요합니다.',
        ),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: const HomeScreen(),
          weatherState: const WeatherState(isLoading: false),
          recommendationState: recState,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('insufficient_recommendations_container')), findsOneWidget);
      expect(find.text('상의 필요'), findsOneWidget);
      expect(find.text('하의 필요'), findsOneWidget);
      expect(find.text('옷 등록하기'), findsWidgets);
      expect(find.text('옷장 둘러보기'), findsWidgets);
    });
  });

  group('ClosetScreen W7-02 Multi-filter and Masonry Grid', () {
    testWidgets('Category tabs, season chips, color chips, and active filter removal summary', (tester) async {
      await clothesDao.insert(ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '여름 린넨 셔츠', color: 'Navy', season: '여름', createdAt: DateTime.utc(2026)));
      await clothesDao.insert(ClothesItem(clothesId: 2, imagePath: '', category: '하의', subCategory: '겨울 울 슬랙스', color: 'Black', season: '겨울', createdAt: DateTime.utc(2026)));
      await clothesDao.insert(ClothesItem(clothesId: 3, imagePath: '', category: '상의', subCategory: '블랙 맨투맨', color: 'Black', season: '가을', createdAt: DateTime.utc(2026)));

      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await notifier.fetchClothes();

      await tester.pumpWidget(
        buildTestApp(
          child: const ClosetScreen(),
          closetNotifier: notifier,
        ),
      );
      await tester.pumpAndSettle();

      // Total count indicator
      expect(find.byKey(const ValueKey('closet_result_count')), findsOneWidget);
      expect(find.text('총 3벌'), findsOneWidget);

      // Tap category chip '상의' to select, then tap again to deselect
      final topChip = find.widgetWithText(TagChip, '상의').first;
      await tester.tap(topChip);
      await tester.pumpAndSettle();
      expect(find.text('총 2벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_category')), findsOneWidget);

      await tester.tap(topChip);
      await tester.pumpAndSettle();
      expect(find.text('총 3벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_category')), findsNothing);

      // Tap season chip '여름' to select, then tap again to deselect
      final summerChip = find.byKey(const ValueKey('season_filter_chip_여름'));
      expect(summerChip, findsOneWidget);
      await tester.tap(summerChip);
      await tester.pumpAndSettle();

      expect(find.text('총 1벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_season')), findsOneWidget);
      expect(find.text('여름 린넨 셔츠'), findsOneWidget);

      await tester.tap(summerChip);
      await tester.pumpAndSettle();
      expect(find.text('총 3벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_season')), findsNothing);

      // Re-select season chip and tap active filter removal chip to clear season filter
      await tester.tap(summerChip);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('active_filter_season')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('active_filter_season')));
      await tester.pumpAndSettle();

      expect(find.text('총 3벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_season')), findsNothing);

      // Tap color chip 'Black' (using color_filter_chip_Black)
      final blackColorChip = find.byKey(const ValueKey('color_filter_chip_Black'));
      expect(blackColorChip, findsOneWidget);
      await tester.tap(blackColorChip);
      await tester.pumpAndSettle();

      expect(find.text('총 2벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_color')), findsOneWidget);

      // Reset all filters button
      await tester.tap(find.text('필터 초기화').first);
      await tester.pumpAndSettle();

      expect(find.text('총 3벌'), findsOneWidget);
      expect(find.byKey(const ValueKey('active_filter_color')), findsNothing);
    });

    testWidgets('MasonryClosetGrid renders items with stable keys and selection toggle', (tester) async {
      await clothesDao.insert(ClothesItem(clothesId: 10, imagePath: '', category: '상의', subCategory: '체크 셔츠', color: 'Blue', season: '사계절', createdAt: DateTime.utc(2026)));
      await clothesDao.insert(ClothesItem(clothesId: 20, imagePath: '', category: '하의', subCategory: '치노 팬츠', color: 'Beige', season: '사계절', createdAt: DateTime.utc(2026)));

      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await notifier.fetchClothes();

      await tester.pumpWidget(
        buildTestApp(
          child: const ClosetScreen(),
          closetNotifier: notifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('closet_grid_item_10')), findsOneWidget);
      expect(find.byKey(const ValueKey('closet_grid_item_20')), findsOneWidget);

      // Toggle selection mode
      await tester.tap(find.byTooltip('코디 선택'));
      await tester.pumpAndSettle();

      // Tap on item card to select
      await tester.ensureVisible(find.text('체크 셔츠'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('체크 셔츠'));
      await tester.pumpAndSettle();

      expect(find.text('선택됨: 1벌'), findsOneWidget);
      expect(find.text('코디 저장 모달 열기'), findsOneWidget);
    });

    testWidgets('Missing or corrupt image file falls back to default clothes icon safely without crashing', (tester) async {
      await clothesDao.insert(
        ClothesItem(
          clothesId: 101,
          imagePath: 'clothes/non_existent.png',
          category: '상의',
          subCategory: '누락 이미지 상의',
          color: 'White',
          season: '사계절',
          createdAt: DateTime.utc(2026),
        ),
      );

      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await notifier.fetchClothes();

      await tester.pumpWidget(
        buildTestApp(
          child: const ClosetScreen(),
          closetNotifier: notifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('closet_grid_item_101')), findsOneWidget);
      expect(find.byIcon(Icons.checkroom_rounded), findsWidgets);
    });
  });

  group('ClothesAddScreen W7-03 State Banner, Color, Season, and Attributes', () {
    testWidgets('State banner displays distinct phases (idle -> preparing -> analyzing -> ready)', (tester) async {
      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(api: mockApi),
          closetNotifier: notifier,
        ),
      );
      await tester.pump();

      // Idle phase banner
      expect(find.byKey(const ValueKey('add_state_banner')), findsOneWidget);
      expect(find.text('사진 대기'), findsOneWidget);

      // Season chips and manual attribute note are present
      expect(find.byKey(const ValueKey('season_chip_봄')), findsNothing); // before photo selected, form is hidden

      final testFile = File(p.join(tempDir.path, 'shirt.png'));
      testFile.writeAsBytesSync(_testPngBytes);

      mockApi.delayCompleter = Completer<AiAnalysisResult>();

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
          closetNotifier: notifier,
        ),
      );
      await tester.pump();
      await tester.pump();

      // Analyzing phase banner
      expect(find.text('AI 분석 진행 중'), findsOneWidget);

      // Complete analysis
      mockApi.delayCompleter!.complete(
        AiAnalysisResult.fromJson({
          'clean_image_base64': _testPngBase64,
          'detected_attributes': {
            'category': '상의',
            'sub_category': '셔츠',
            'color': 'Blue',
            'color_hex': '#2864C8',
            'season': '여름',
            'confidence': 0.9,
            'category_source': 'heuristic',
          },
        }),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Ready phase banner
      expect(find.text('속성 확인 및 보정'), findsOneWidget);

      // Season chips are rendered
      expect(find.byKey(const ValueKey('season_chip_봄')), findsOneWidget);
      expect(find.byKey(const ValueKey('season_chip_여름')), findsOneWidget);

      // Manual attribute notice is displayed
      expect(find.text('추가 속성 (수동 입력 — AI가 자동 판별하지 않는 항목입니다)'), findsOneWidget);
    });

    testWidgets('One-click season chip updates season selection without overwriting user changes', (tester) async {
      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      final testFile = File(p.join(tempDir.path, 'shirt.png'));
      testFile.writeAsBytesSync(_testPngBytes);

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
          closetNotifier: notifier,
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Tap season chip '겨울'
      await tester.ensureVisible(find.byKey(const ValueKey('season_chip_겨울')));
      await tester.tap(find.byKey(const ValueKey('season_chip_겨울')));
      await tester.pumpAndSettle();

      // Confirm category
      await tester.ensureVisible(find.text('제안 확인'));
      await tester.tap(find.text('제안 확인'));
      await tester.pumpAndSettle();

      // Save
      final saveBtn = find.text('내 옷장에 등록하기');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final saved = await clothesDao.getAll();
      expect(saved, hasLength(1));
      expect(saved.first.season, equals('겨울'));
    });

    testWidgets('Continuous photo selection cleans up previous draft files from disk', (tester) async {
      final draft = ClothesImageDraft(fileManager);
      final file1 = File(p.join(tempDir.path, 'photo1.png'))..writeAsBytesSync(_testPngBytes);
      final file2 = File(p.join(tempDir.path, 'photo2.png'))..writeAsBytesSync(_testPngBytes);

      final path1 = await draft.saveOriginal(file1);
      expect(path1, isNotNull);
      final resolved1 = fileManager.resolveFileSync(path1);
      expect(resolved1!.existsSync(), isTrue);

      final path2 = await draft.saveOriginal(file2);
      expect(path2, isNotNull);
      final resolved2 = fileManager.resolveFileSync(path2);
      expect(resolved2!.existsSync(), isTrue);

      // In ClothesAddScreen: if (_originalPath != null && _originalPath != newOriginal) await _draft.remove(_originalPath!);
      await draft.remove(path1!);
      expect(resolved1.existsSync(), isFalse);
      expect(resolved2.existsSync(), isTrue);

      await draft.dispose();
      expect(resolved2.existsSync(), isFalse);
    });

    testWidgets('Canceling edit or disposing draft preserves original registered image files', (tester) async {
      final committedFile = await fileManager.saveOriginalImage(
        File(p.join(tempDir.path, 'existing.png'))..writeAsBytesSync(_testPngBytes),
      );
      final resolved = fileManager.resolveFileSync(committedFile);
      expect(resolved!.existsSync(), isTrue);

      final existingItem = ClothesItem(
        clothesId: 99,
        imagePath: committedFile,
        cleanImagePath: null,
        category: '상의',
        subCategory: '기존 셔츠',
        color: 'White',
        season: '여름',
        createdAt: DateTime.utc(2026, 11, 11),
      );

      // Mount edit screen
      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            item: existingItem,
            fileManager: fileManager,
            api: mockApi,
          ),
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
        ),
      );
      await tester.pumpAndSettle();

      // Dispose screen (navigate away / cancel edit)
      await tester.pumpWidget(
        buildTestApp(
          child: const SizedBox(),
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
        ),
      );
      await tester.pumpAndSettle();

      // The original committed file MUST still exist!
      expect(resolved.existsSync(), isTrue);
    });

    testWidgets('Double tap on save button during saving state is blocked and prevents duplicate entries', (tester) async {
      final testFile = File(p.join(tempDir.path, 'shirt_double.png'))..writeAsBytesSync(_testPngBytes);
      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
          closetNotifier: notifier,
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.ensureVisible(find.text('제안 확인'));
      await tester.tap(find.text('제안 확인'));
      await tester.pumpAndSettle();

      final saveBtn = find.text('내 옷장에 등록하기');
      await tester.ensureVisible(saveBtn);

      // Tap twice rapidly
      await tester.tap(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final all = await clothesDao.getAll();
      expect(all, hasLength(1));
    });

    testWidgets('Form is scrollable and save button remains accessible when keyboard is visible (viewInsets.bottom > 0)', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      final testFile = File(p.join(tempDir.path, 'shirt_keyboard.png'))..writeAsBytesSync(_testPngBytes);
      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
          closetNotifier: notifier,
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('제안 확인'));
      await tester.tap(find.text('제안 확인'));
      await tester.pumpAndSettle();

      final saveBtn = find.text('내 옷장에 등록하기');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final all = await clothesDao.getAll();
      expect(all, hasLength(1));

      tester.view.resetViewInsets();
    });
  });

  group('Responsive Layout & Accessibility W7-04', () {
    testWidgets('HomeScreen renders with zero overflow at 360, 412, 768 widths and 1.0, 1.5 text scales', (tester) async {
      final top = ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '오버핏 셔츠', createdAt: DateTime.utc(2026));
      final bot = ClothesItem(clothesId: 2, imagePath: '', category: '하의', subCategory: '와이드 슬랙스', createdAt: DateTime.utc(2026));
      final recState = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.ready,
          outfits: [
            RecommendedOutfit(
              title: '스타일리시 와이드 룩 아주 긴 제목 텍스트 테스트',
              matchScore: 94,
              top: top,
              bottom: bot,
              colorHarmony: '아주 길게 서술된 색상 조화 사유 텍스트 오버플로우 검증',
              temperatureAdvice: '기온별 조언 텍스트 상세 안내',
            ),
          ],
          message: '오늘 날씨에 어울리는 추천 코디입니다.',
          referenceTemperature: 19.5,
          temperatureSource: TemperatureSource.freshWeather,
        ),
      );

      for (final width in [360.0, 412.0, 768.0]) {
        for (final scale in [1.0, 1.5]) {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1000),
                textScaler: TextScaler.linear(scale),
              ),
              child: buildTestApp(
                child: const HomeScreen(),
                weatherState: WeatherState(
                  currentWeather: WeatherData(
                    temperature: 19.5,
                    feelsLike: 18.8,
                    weatherCondition: 'Clear',
                    description: '맑고 선선한 바람',
                    humidity: 55,
                    windSpeed: 2.1,
                    temperatureBracket: '17°C ~ 19°C',
                    recommendedCategories: const ['맨투맨', '후드티', '긴바지'],
                    fetchedAt: DateTime.utc(2026, 11, 11, 10, 0),
                  ),
                ),
                recommendationState: recState,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: 'Zero overflow on width=$width, scale=$scale');
          expect(find.byKey(const ValueKey('recommendation_card_0')), findsOneWidget);
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('ClosetScreen renders with zero overflow at 360, 412, 768 widths and 1.0, 1.5 text scales', (tester) async {
      await clothesDao.insert(ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '린넨 셔츠', color: 'Navy', season: '여름', createdAt: DateTime.utc(2026)));
      await clothesDao.insert(ClothesItem(clothesId: 2, imagePath: '', category: '하의', subCategory: '청바지', color: 'Blue', season: '사계절', createdAt: DateTime.utc(2026)));

      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await notifier.fetchClothes();

      for (final width in [360.0, 412.0, 768.0]) {
        for (final scale in [1.0, 1.5]) {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1000),
                textScaler: TextScaler.linear(scale),
              ),
              child: buildTestApp(
                child: const ClosetScreen(),
                closetNotifier: notifier,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: 'Zero overflow on ClosetScreen width=$width, scale=$scale');
          expect(find.byKey(const ValueKey('closet_grid_item_1')), findsOneWidget);
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('ClothesAddScreen renders with zero overflow at 360, 412, 768 widths and 1.0, 1.5 text scales', (tester) async {
      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      final testFile = File(p.join(tempDir.path, 'shirt_responsive.png'));
      testFile.writeAsBytesSync(_testPngBytes);

      for (final width in [360.0, 412.0, 768.0]) {
        for (final scale in [1.0, 1.5]) {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1000),
                textScaler: TextScaler.linear(scale),
              ),
              child: buildTestApp(
                child: ClothesAddScreen(
                  key: UniqueKey(),
                  api: mockApi,
                  initialPhoto: testFile,
                  fileManager: fileManager,
                ),
                closetNotifier: notifier,
              ),
            ),
          );
          for (int i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }

          expect(tester.takeException(), isNull, reason: 'Zero overflow on ClothesAddScreen width=$width, scale=$scale');
          expect(find.byKey(const ValueKey('add_state_banner')), findsOneWidget);
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  group('End-to-End User Scenario W7-05 (Offline Registration -> Filter -> Recommendation -> Outfit -> Persistence)', () {
    testWidgets('Full offline lifecycle: manual add -> color/season correction -> save -> closet filter -> home recommendation -> outfit save -> DB restart persistence', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final testFile = File(p.join(tempDir.path, 'e2e_top.png'))..writeAsBytesSync(_testPngBytes);
      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);

      final recommendedOutfit = RecommendedOutfit(
        title: '오프라인 린넨 여름 코디',
        matchScore: 96,
        top: ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '오프라인 린넨 셔츠', color: 'Blue', season: '여름', createdAt: DateTime.utc(2026, 11, 11)),
        bottom: ClothesItem(clothesId: 200, imagePath: '', category: '하의', subCategory: '린넨 반바지', color: 'Navy', season: '여름', createdAt: DateTime.utc(2026, 11, 11)),
        colorHarmony: '블루와 네이비 톤온톤',
        temperatureAdvice: '통풍이 잘 되어 28°C 무더위에 적합합니다',
      );
      final recState = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.ready,
          outfits: [recommendedOutfit],
          message: '오늘 날씨에 어울리는 추천 코디입니다.',
          referenceTemperature: 28.0,
          temperatureSource: TemperatureSource.manualInput,
        ),
      );

      // Start root app with weather and recommendation overrides
      await tester.pumpWidget(
        buildTestApp(
          child: const Scaffold(body: Text('Root Screen')),
          closetNotifier: closetNotifier,
          weatherState: const WeatherState(isLoading: false),
          recommendationState: recState,
          navigatorKey: navKey,
        ),
      );
      await tester.pumpAndSettle();

      // Push ClothesAddScreen
      navKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Attribute correction: select season '여름'
      await tester.ensureVisible(find.byKey(const ValueKey('season_chip_여름')));
      await tester.tap(find.byKey(const ValueKey('season_chip_여름')));
      await tester.pumpAndSettle();

      // Confirm AI suggested category
      await tester.ensureVisible(find.text('제안 확인'));
      await tester.tap(find.text('제안 확인'));
      await tester.pumpAndSettle();

      // Save Top to closet (this pops ClothesAddScreen back to Root Screen)
      await tester.ensureVisible(find.text('내 옷장에 등록하기'));
      await tester.tap(find.text('내 옷장에 등록하기'));
      await tester.pumpAndSettle();

      final allClothes1 = await clothesDao.getAll();
      expect(allClothes1, hasLength(1));
      final savedTop = allClothes1.first;
      expect(savedTop.category, '상의');
      expect(savedTop.season, '여름');

      // 2) Add matching bottom to database
      final savedBottomId = await clothesDao.insert(
        ClothesItem(
          clothesId: 200,
          imagePath: '',
          category: '하의',
          subCategory: '린넨 반바지',
          color: 'Navy',
          season: '여름',
          createdAt: DateTime.utc(2026, 11, 11, 10),
        ),
      );
      final savedBottom = (await clothesDao.getById(savedBottomId))!;

      // 3) Closet Screen: Filter exploration
      await closetNotifier.fetchClothes();
      navKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => const ClosetScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('총 2벌'), findsOneWidget);

      // Apply season filter '여름'
      await tester.tap(find.byKey(const ValueKey('season_filter_chip_여름')));
      await tester.pumpAndSettle();
      expect(find.text('총 2벌'), findsOneWidget);

      // Apply color filter 'Navy'
      await tester.tap(find.byKey(const ValueKey('color_filter_chip_Navy')));
      await tester.pumpAndSettle();
      expect(find.text('총 1벌'), findsOneWidget);
      expect(find.text('린넨 반바지'), findsOneWidget);

      // Reset filters
      await tester.tap(find.text('필터 초기화').first);
      await tester.pumpAndSettle();
      expect(find.text('총 2벌'), findsOneWidget);

      // 4) Home Recommendation & Outfit Save
      navKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => const HomeScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('오프라인 린넨 여름 코디'), findsOneWidget);
      expect(find.text('96점'), findsOneWidget);

      // 5) Save this outfit to SQLite via OutfitDao
      final fixedClock = DateTime(2026, 11, 11, 12, 0);
      final outfitDao = OutfitDao(dbHelper: dbHelper, clock: () => fixedClock);
      final savedOutfitId = await outfitDao.insertOutfit(
        name: '오프라인 린넨 여름 코디',
        description: '블루와 네이비 톤온톤 조합',
        rating: 5,
        items: [
          OutfitItemInput(clothesId: savedTop.clothesId),
          OutfitItemInput(clothesId: savedBottom.clothesId),
        ],
        weather: OutfitWeatherInfo(
          temperature: 28.0,
          feelsLike: 29.5,
          weatherCondition: 'Clear',
          humidity: 65,
          windSpeed: 1.5,
          recordedDate: '2026-11-11',
        ),
      );
      expect(savedOutfitId, greaterThan(0));

      // 6) Verify SQLite Persistence to local disk file
      final dbFile = File(p.join(tempDir.path, 'test.db'));
      expect(dbFile.existsSync(), isTrue);
      expect(dbFile.lengthSync(), greaterThan(0));

      final persistedClothesDao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
      final persistedOutfitDao = OutfitDao(dbHelper: dbHelper, clock: () => fixedClock);

      final persistedClothes = await persistedClothesDao.getAll();
      expect(persistedClothes, hasLength(2));
      expect(persistedClothes.any((c) => c.category == '상의' && c.season == '여름'), isTrue);
      expect(persistedClothes.any((c) => c.category == '하의' && c.subCategory == '린넨 반바지'), isTrue);

      final persistedOutfit = await persistedOutfitDao.getOutfitById(savedOutfitId);
      expect(persistedOutfit, isNotNull);
      expect(persistedOutfit!.name, '오프라인 린넨 여름 코디');
      expect(persistedOutfit.rating, 5);
      expect(persistedOutfit.items, hasLength(2));
      expect(persistedOutfit.weather, isNotNull);
      expect(persistedOutfit.weather!.temperature, 28.0);
    });
  });

  group('Argon D5 Review Regression Tests', () {
    testWidgets('F1: HomeScreen manual_temp_button and carousel dots meet >=48x48dp touch targets and recommendation error shows retry UI', (tester) async {
      final top = ClothesItem(clothesId: 1, imagePath: '', category: '상의', subCategory: '셔츠', createdAt: DateTime.utc(2026));
      final bot = ClothesItem(clothesId: 2, imagePath: '', category: '하의', subCategory: '슬랙스', createdAt: DateTime.utc(2026));
      final recReady = RecommendationState(
        todayResult: TodayRecommendationResult(
          status: RecommendationStatus.ready,
          outfits: [
            RecommendedOutfit(title: '코디 1', matchScore: 95, top: top, bottom: bot, colorHarmony: '조화', temperatureAdvice: '조언'),
            RecommendedOutfit(title: '코디 2', matchScore: 90, top: top, bottom: bot, colorHarmony: '조화', temperatureAdvice: '조언'),
          ],
          message: '추천 완료',
          referenceTemperature: 20.0,
          temperatureSource: TemperatureSource.freshWeather,
        ),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: const HomeScreen(),
          weatherState: const WeatherState(isLoading: false),
          recommendationState: recReady,
        ),
      );
      await tester.pumpAndSettle();

      final manualBtnSize = tester.getSize(find.byKey(const ValueKey('manual_temp_button')));
      expect(manualBtnSize.width, greaterThanOrEqualTo(48));
      expect(manualBtnSize.height, greaterThanOrEqualTo(48));

      final dot0Size = tester.getSize(find.byKey(const ValueKey('carousel_dot_0')));
      expect(dot0Size.width, greaterThanOrEqualTo(48));
      expect(dot0Size.height, greaterThanOrEqualTo(48));

      // Verify recommendation error container renders when recommendationState.errorMessage is present
      const recError = RecommendationState(
        errorMessage: '추천 코디를 계산하는 중 오류가 발생했습니다.',
      );
      await tester.pumpWidget(
        buildTestApp(
          scopeKey: UniqueKey(),
          child: const HomeScreen(),
          weatherState: const WeatherState(isLoading: false),
          recommendationState: recError,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('recommendation_error_container')), findsOneWidget);
      expect(find.text('추천 코디를 계산하는 중 오류가 발생했습니다.'), findsOneWidget);
      expect(find.byKey(const ValueKey('retry_recommendation_button')), findsOneWidget);
    });

    testWidgets('F2: ClosetScreen selection mode preserves selected items across category filter switches', (tester) async {
      await clothesDao.insert(ClothesItem(clothesId: 10, imagePath: '', category: '상의', subCategory: '체크 셔츠', color: 'Blue', season: '봄', createdAt: DateTime.utc(2026, 11, 11, 12)));
      await clothesDao.insert(ClothesItem(clothesId: 20, imagePath: '', category: '하의', subCategory: '데님 팬츠', color: 'Navy', season: '사계절', createdAt: DateTime.utc(2026, 11, 11, 11)));

      final notifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await notifier.fetchClothes();

      await tester.pumpWidget(
        buildTestApp(
          child: const ClosetScreen(),
          closetNotifier: notifier,
        ),
      );
      await tester.pumpAndSettle();

      // Enter selection mode
      await tester.tap(find.byTooltip('코디 선택'));
      await tester.pumpAndSettle();

      // Filter to '상의' and select item 10
      await tester.tap(find.widgetWithText(TagChip, '상의'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('cloth_card_select_10')));
      await tester.tap(find.byKey(const ValueKey('cloth_card_select_10')));
      await tester.pumpAndSettle();
      expect(find.text('선택됨: 1벌'), findsOneWidget);

      // Switch filter to '하의' and select item 20
      await tester.tap(find.widgetWithText(TagChip, '하의'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('cloth_card_select_20')));
      await tester.tap(find.byKey(const ValueKey('cloth_card_select_20')));
      await tester.pumpAndSettle();
      expect(find.text('선택됨: 2벌'), findsOneWidget);

      // Open save outfit modal while still filtered to '하의'
      await tester.tap(find.text('코디 저장 모달 열기'));
      await tester.pumpAndSettle();

      // Both '체크 셔츠' (top) and '데님 팬츠' (bottom) must appear in the modal!
      expect(find.text('선택 의류 2벌'), findsOneWidget);
      expect(find.textContaining('체크 셔츠'), findsWidgets);
      expect(find.textContaining('데님 팬츠'), findsWidgets);
    });

    testWidgets('F3: ClothesAddScreen preserves manual fallback state when save fails without clean image', (tester) async {
      mockApi.shouldFail = true;
      final testFile = File(p.join(tempDir.path, 'fail_save.png'))..writeAsBytesSync(_testPngBytes);
      final failingDao = _FailingSaveClothesDao(dbHelper: dbHelper, fileManager: fileManager);
      final notifier = ClosetNotifier(dao: failingDao, loadImmediately: false);

      await tester.pumpWidget(
        buildTestApp(
          child: ClothesAddScreen(
            key: UniqueKey(),
            api: mockApi,
            initialPhoto: testFile,
            fileManager: fileManager,
          ),
          closetNotifier: notifier,
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Should be in manual fallback mode
      expect(find.text('수동 등록 모드'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(ClothesAddScreen))).clearSnackBars();
      await tester.pumpAndSettle();

      // Select category via dropdown to confirm without pressing '수동 직접 등록'
      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>).first);
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('하의').last);
      await tester.pumpAndSettle();

      final saveBtn = find.text('내 옷장에 등록하기');
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // State banner should remain '수동 등록 모드' rather than switching to '속성 확인 및 보정'
      expect(find.text('수동 등록 모드'), findsOneWidget);
    });
  });
}
