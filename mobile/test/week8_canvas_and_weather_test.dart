import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/core/location/location_service.dart';
import 'package:smart_closet/core/network/api_service.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/theme/app_theme.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/closet_screen.dart';
import 'package:smart_closet/screens/home_screen.dart';
import 'package:smart_closet/screens/outfit_canvas_screen.dart';
import 'package:smart_closet/screens/weather_outfit_screen.dart';
import 'package:smart_closet/widgets/tag_chip.dart';

class _StubWeatherApi extends ApiService {
  final double temp;
  _StubWeatherApi({this.temp = 19.0});

  @override
  Future<Response> getCurrentWeather({
    double lat = 37.5665,
    double lon = 126.9780,
  }) async {
    return Response(
      requestOptions: RequestOptions(path: '/weather/current'),
      statusCode: 200,
      data: {
        'temperature': temp,
        'feels_like': temp - 0.5,
        'weather_condition': 'Clear',
        'description': '맑음',
        'humidity': 50,
        'wind_speed': 2.0,
        'temperature_bracket': '17℃ ~ 19℃ (가을/봄)',
        'recommended_categories': const ['맨투맨', '가디건', '슬랙스'],
        'observed_at': '2026-11-18T03:00:00Z',
        'fetched_at': '2026-11-18T03:00:00Z',
        'cache_expires_at': '2026-11-18T03:30:00Z',
        'cached': false,
        'location_name': 'Seoul',
      },
    );
  }
}

class _FakeRecommendationNotifier extends RecommendationNotifier {
  _FakeRecommendationNotifier(RecommendationState initial)
      : super(loadImmediately: false) {
    state = initial;
  }

  @override
  Future<void> refreshRecommendations([WeatherState? weatherState]) async {}
}

class _DelayedOutfitDao extends OutfitDao {
  final Map<double, Completer<List<Outfit>>> completers = {};

  _DelayedOutfitDao({required super.dbHelper, super.clock});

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

Position _makePos() => Position(
      latitude: 37.5665,
      longitude: 126.9780,
      timestamp: DateTime.utc(2026, 11, 18, 3, 0, 0),
      accuracy: 10.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late LocalFileManager fileManager;
  late ClothesDao clothesDao;
  late OutfitDao outfitDao;
  late DateTime fixedNow;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('week8_test_');
    dbHelper = DatabaseHelper.forDatabase(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(tempDir.path, 'week8.db'),
    );
    await dbHelper.database;
    final docDir = Directory(p.join(tempDir.path, 'docs'))
      ..createSync(recursive: true);
    fileManager = LocalFileManager.inDirectory(docDir);
    LocalFileManager.setTestInstance(fileManager);
    clothesDao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
    fixedNow = DateTime(2026, 11, 18, 12, 0, 0);
    outfitDao = OutfitDao(dbHelper: dbHelper, clock: () => fixedNow);
  });

  tearDown(() async {
    LocalFileManager.setTestInstance(null);
    await dbHelper.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<ClothesItem> insertCloth({
    required String category,
    required String subCategory,
    String color = 'Navy',
    String season = '사계절',
  }) async {
    final id = await clothesDao.insert(
      ClothesItem(
        clothesId: 0,
        imagePath: '',
        category: category,
        subCategory: subCategory,
        color: color,
        season: season,
        createdAt: DateTime.utc(2026, 11, 18),
      ),
    );
    return (await clothesDao.getById(id))!;
  }

  WeatherNotifier makeWeatherNotifier({double temp = 19.0, bool load = true}) {
    return WeatherNotifier(
      api: _StubWeatherApi(temp: temp),
      location: LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.always,
        getCurrentPosition: () async => _makePos(),
      ),
      clock: () => DateTime.utc(2026, 11, 18, 3, 5, 0),
      loadImmediately: load,
    );
  }

  Widget buildApp({
    required Widget child,
    ClosetNotifier? closetNotifier,
    OutfitNotifier? outfitNotifier,
    WeatherNotifier? weatherNotifier,
    RecommendationNotifier? recommendationNotifier,
    GlobalKey<NavigatorState>? navigatorKey,
  }) {
    return ProviderScope(
      overrides: [
        if (closetNotifier != null)
          closetProvider.overrideWith((_) => closetNotifier),
        if (outfitNotifier != null)
          outfitProvider.overrideWith((_) => outfitNotifier),
        if (weatherNotifier != null)
          weatherProvider.overrideWith((_) => weatherNotifier),
        if (recommendationNotifier != null)
          recommendationProvider.overrideWith((_) => recommendationNotifier),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        navigatorKey: navigatorKey,
        home: child,
      ),
    );
  }

  group('W8-02: OutfitItem Canvas Transform Persistence & Compatibility', () {
    test('encodes/decodes canvas coordinates, scale, rotation, and preserves clean layerRole & weather snapshot', () async {
      final top = await insertCloth(category: '상의', subCategory: '옥스포드 셔츠');
      final outer = await insertCloth(category: '아우터', subCategory: '울 코트');

      // 1. Insert with canvas transform
      final outfitId = await outfitDao.insertOutfit(
        name: '캔버스 저장 코디',
        rating: 5,
        items: [
          OutfitItemInput(
            clothesId: top.clothesId,
            layerRole: 'top',
            zIndex: 10,
            posX: 0.25,
            posY: 0.40,
            scale: 1.35,
            rotation: -0.30,
          ),
          OutfitItemInput(
            clothesId: outer.clothesId,
            layerRole: 'outer',
            zIndex: 30,
            posX: 0.72,
            posY: 0.28,
            scale: 0.85,
            rotation: 0.15,
          ),
        ],
        weather: OutfitWeatherInfo(
          temperature: 14.2,
          feelsLike: 12.8,
          weatherCondition: 'Clouds',
          recordedDate: OutfitWeatherInfo.formatLocalDate(fixedNow),
        ),
      );

      final loaded = await outfitDao.getOutfitById(outfitId);
      expect(loaded, isNotNull);
      expect(loaded!.items, hasLength(2));

      // Ordered by zIndex DESC
      final loadedOuter = loaded.items.first;
      final loadedTop = loaded.items.last;
      expect(loadedOuter.clothes.clothesId, equals(outer.clothesId));
      expect(loadedOuter.layerRole, equals('outer'));
      expect(loadedOuter.hasCanvasTransform, isTrue);
      expect(loadedOuter.posX, closeTo(0.72, 1e-3));
      expect(loadedOuter.posY, closeTo(0.28, 1e-3));
      expect(loadedOuter.scale, closeTo(0.85, 1e-3));
      expect(loadedOuter.rotation, closeTo(0.15, 1e-3));

      expect(loadedTop.clothes.clothesId, equals(top.clothesId));
      expect(loadedTop.layerRole, equals('top'));
      expect(loadedTop.posX, closeTo(0.25, 1e-3));
      expect(loadedTop.posY, closeTo(0.40, 1e-3));
      expect(loadedTop.scale, closeTo(1.35, 1e-3));
      expect(loadedTop.rotation, closeTo(-0.30, 1e-3));

      // Check getAllOutfits and getOutfitsByTemperature also hydrate transforms
      final byTemp = await outfitDao.getOutfitsByTemperature(temperature: 15.0);
      expect(byTemp.single.items.first.posX, closeTo(0.72, 1e-3));

      // 2. Update canvas layout and verify original weather snapshot remains immutable
      await outfitDao.updateOutfit(
        outfitId: outfitId,
        name: '수정된 캔버스 코디',
        rating: 4,
        items: [
          OutfitItemInput(
            clothesId: top.clothesId,
            layerRole: 'top',
            zIndex: 50,
            posX: 0.60,
            posY: 0.55,
            scale: 1.5,
            rotation: 0.25,
          ),
        ],
      );

      final updated = await outfitDao.getOutfitById(outfitId);
      expect(updated!.name, equals('수정된 캔버스 코디'));
      expect(updated.items.single.posX, closeTo(0.60, 1e-3));
      expect(updated.items.single.scale, closeTo(1.5, 1e-3));
      expect(updated.weather!.temperature, equals(14.2));
      expect(updated.weather!.weatherCondition, equals('Clouds'));

      // 3. Legacy outfit without coordinates stays clean and hasCanvasTransform == false
      final legacyId = await outfitDao.insertOutfit(
        name: '레거시 코디',
        rating: 5,
        items: [
          OutfitItemInput(clothesId: top.clothesId, layerRole: 'top', zIndex: 2),
        ],
      );
      final legacyLoaded = await outfitDao.getOutfitById(legacyId);
      expect(legacyLoaded!.items.single.layerRole, equals('top'));
      expect(legacyLoaded.items.single.hasCanvasTransform, isFalse);
      expect(legacyLoaded.items.single.posX, isNull);
      expect(legacyLoaded.items.single.posY, isNull);
      expect(legacyLoaded.items.single.scale, equals(1.0));
      expect(legacyLoaded.items.single.rotation, equals(0.0));
    });
  });

  group('W8-01 & W8-02: Interactive OutfitCanvasScreen', () {
    testWidgets('drag movement, clamping, 4-way layer z-index reorder, scale, rotation, reset, and save', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '니트 티셔츠');
      final outer = await insertCloth(category: '아우터', subCategory: '트렌치 코트');
      final bottom = await insertCloth(category: '하의', subCategory: '슬랙스');

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await closetNotifier.fetchClothes();
      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      final weatherNotifier = makeWeatherNotifier(temp: 17.5);
      await weatherNotifier.fetchWeather();

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        buildApp(
          navigatorKey: navKey,
          closetNotifier: closetNotifier,
          outfitNotifier: outfitNotifier,
          weatherNotifier: weatherNotifier,
          child: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => OutfitCanvasScreen(
            initialItems: [top, outer, bottom],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Canvas exists and outer (z=30) > top (z=20) > bottom (z=10)
      expect(find.byKey(const ValueKey('outfit_interactive_canvas')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${outer.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${top.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${bottom.clothesId}')), findsOneWidget);

      // Selected by default is frontmost (outer, z:30)
      expect(find.text('레이어 순서 (z: 30)'), findsOneWidget);

      // Drag outer item and verify center moved
      final outerFinder = find.byKey(ValueKey('canvas_item_${outer.clothesId}'));
      final beforeCenter = tester.getCenter(outerFinder);
      await tester.drag(outerFinder, const Offset(50, 30));
      await tester.pumpAndSettle();
      final afterCenter = tester.getCenter(outerFinder);
      expect(afterCenter.dx, greaterThan(beforeCenter.dx));
      expect(afterCenter.dy, greaterThan(beforeCenter.dy));

      // Drag way outside bounds -> remains clamped inside canvas rect
      final canvasRect = tester.getRect(find.byKey(const ValueKey('outfit_interactive_canvas')));
      await tester.drag(outerFinder, const Offset(1500, 1500));
      await tester.pumpAndSettle();
      final clampedCenter = tester.getCenter(outerFinder);
      expect(clampedCenter.dx, lessThanOrEqualTo(canvasRect.right));
      expect(clampedCenter.dy, lessThanOrEqualTo(canvasRect.bottom));

      // Layer reorder: send outer to back (z: 0), then forward (z: 10), then front (z: 20)
      final toBackBtn = find.byKey(const ValueKey('layer_send_to_back_button'));
      await tester.ensureVisible(toBackBtn);
      await tester.tap(toBackBtn);
      await tester.pumpAndSettle();
      expect(find.text('레이어 순서 (z: 0)'), findsOneWidget);

      final forwardBtn = find.byKey(const ValueKey('layer_bring_forward_button'));
      await tester.ensureVisible(forwardBtn);
      await tester.tap(forwardBtn);
      await tester.pumpAndSettle();
      expect(find.text('레이어 순서 (z: 10)'), findsOneWidget);

      final toFrontBtn = find.byKey(const ValueKey('layer_bring_to_front_button'));
      await tester.ensureVisible(toFrontBtn);
      await tester.tap(toFrontBtn);
      await tester.pumpAndSettle();
      expect(find.text('레이어 순서 (z: 20)'), findsOneWidget);

      final backwardBtn = find.byKey(const ValueKey('layer_send_backward_button'));
      await tester.ensureVisible(backwardBtn);
      await tester.tap(backwardBtn);
      await tester.pumpAndSettle();
      expect(find.text('레이어 순서 (z: 10)'), findsOneWidget);

      // Scale up / down & rotate
      final scaleUpBtn = find.byKey(const ValueKey('scale_up_button'));
      await tester.ensureVisible(scaleUpBtn);
      await tester.tap(scaleUpBtn);
      await tester.tap(scaleUpBtn);
      await tester.pumpAndSettle();
      expect(find.text('크기 120%'), findsOneWidget);

      final scaleDownBtn = find.byKey(const ValueKey('scale_down_button'));
      await tester.ensureVisible(scaleDownBtn);
      await tester.tap(scaleDownBtn);
      await tester.pumpAndSettle();
      expect(find.text('크기 110%'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('rotate_right_button')));
      await tester.tap(find.byKey(const ValueKey('rotate_right_button')));
      await tester.pumpAndSettle();

      // Remove bottom item, then save
      final bottomItemFinder =
          find.byKey(ValueKey('canvas_item_${bottom.clothesId}'));
      await tester.ensureVisible(bottomItemFinder);
      await tester.pumpAndSettle();
      await tester.tap(bottomItemFinder);
      await tester.pumpAndSettle();
      final removeBtn = find.byKey(const ValueKey('remove_canvas_item_button'));
      await tester.ensureVisible(removeBtn);
      await tester.pumpAndSettle();
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('canvas_item_${bottom.clothesId}')), findsNothing);

      // Save outfit
      final saveBtn = find.widgetWithText(ElevatedButton, '코디 저장하기');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final savedAll = await outfitDao.getAllOutfits();
      expect(savedAll, hasLength(1));
      final saved = savedAll.single;
      expect(saved.items, hasLength(2));
      final savedOuter = saved.items.firstWhere(
        (e) => e.clothes.clothesId == outer.clothesId,
      );
      expect(savedOuter.scale, closeTo(1.1, 1e-2));
      expect(savedOuter.rotation, closeTo(0.15, 1e-2));
      expect(savedOuter.hasCanvasTransform, isTrue);

      // Reset transform check on fresh canvas
      navKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => OutfitCanvasScreen(existingOutfit: saved),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('canvas_item_${outer.clothesId}')));
      await tester.pumpAndSettle();
      expect(find.text('크기 110%'), findsOneWidget);

      final resetBtn = find.byKey(const ValueKey('reset_transform_button'));
      await tester.ensureVisible(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(find.text('크기 100%'), findsOneWidget);
    });

    testWidgets('unfiltered closet picker shows all items even when ClosetScreen has active category filter', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '화이트 셔츠');
      final bottom = await insertCloth(category: '하의', subCategory: '블랙 슬랙스');

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      // Filter ClosetNotifier to ONLY '하의'
      await closetNotifier.fetchClothes(category: '하의');
      expect(closetNotifier.state.items, hasLength(1));
      expect(closetNotifier.state.items.single.clothesId, equals(bottom.clothesId));

      await tester.pumpWidget(
        buildApp(
          closetNotifier: closetNotifier,
          outfitNotifier: OutfitNotifier(dao: outfitDao, loadImmediately: false),
          weatherNotifier: makeWeatherNotifier(load: false),
          child: const OutfitCanvasScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Open full closet picker
      await tester.ensureVisible(find.byKey(const ValueKey('open_closet_picker_button')));
      await tester.tap(find.byKey(const ValueKey('open_closet_picker_button')));
      await tester.pumpAndSettle();

      // Both top and bottom are available despite active '하의' filter
      expect(find.byKey(ValueKey('picker_item_${top.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('picker_item_${bottom.clothesId}')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('picker_item_${top.clothesId}')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('canvas_item_${top.clothesId}')), findsOneWidget);
    });
  });

  group('W8-03: WeatherOutfitScreen Virtual Temperature Slider & Layered Preview', () {
    testWidgets('virtual temperature slider and ±1°C buttons query ±3.5°C, combine condition filter, and show detail canvas preview', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '가디건');
      final bottom = await insertCloth(category: '하의', subCategory: '치노 팬츠');

      await outfitDao.insertOutfit(
        name: '봄 14도 비 오는 코디',
        rating: 5,
        items: [
          OutfitItemInput(
            clothesId: top.clothesId,
            layerRole: 'top',
            zIndex: 20,
            posX: 0.45,
            posY: 0.30,
          ),
          OutfitItemInput(
            clothesId: bottom.clothesId,
            layerRole: 'bottom',
            zIndex: 10,
            posX: 0.50,
            posY: 0.65,
          ),
        ],
        weather: OutfitWeatherInfo(
          temperature: 14.0,
          feelsLike: 13.0,
          weatherCondition: 'Rain',
          recordedDate: OutfitWeatherInfo.formatLocalDate(fixedNow),
        ),
      );

      await outfitDao.insertOutfit(
        name: '가을 15도 맑은 코디',
        rating: 4,
        items: [OutfitItemInput(clothesId: top.clothesId)],
        weather: OutfitWeatherInfo(
          temperature: 15.0,
          feelsLike: 14.5,
          weatherCondition: 'Clear',
          recordedDate: OutfitWeatherInfo.formatLocalDate(fixedNow),
        ),
      );

      await outfitDao.insertOutfit(
        name: '한여름 29도 코디',
        rating: 5,
        items: [OutfitItemInput(clothesId: top.clothesId)],
        weather: OutfitWeatherInfo(
          temperature: 29.0,
          feelsLike: 30.0,
          weatherCondition: 'Clear',
          recordedDate: OutfitWeatherInfo.formatLocalDate(fixedNow),
        ),
      );

      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      final weatherNotifier = makeWeatherNotifier(temp: 29.0);
      await weatherNotifier.fetchWeather();

      await tester.pumpWidget(
        buildApp(
          outfitNotifier: outfitNotifier,
          weatherNotifier: weatherNotifier,
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
          child: const WeatherOutfitScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Initially on "현재 날씨" (29.0°C) -> shows 29°C outfit
      expect(find.text('한여름 29도 코디'), findsOneWidget);
      expect(find.text('봄 14도 비 오는 코디'), findsNothing);

      // Tap virtual_temp_minus_button from initial 18.0 -> 17.0°C (±3.5 => 13.5~20.5°C)
      await tester.tap(find.byKey(const ValueKey('virtual_temp_minus_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('가상 17.0°C'), findsOneWidget);
      expect(find.text('봄 14도 비 오는 코디'), findsOneWidget);
      expect(find.text('가을 15도 맑은 코디'), findsOneWidget);
      expect(find.text('한여름 29도 코디'), findsNothing);

      // Drag slider right to higher temp (> 26°C) -> switches to hot weather outfit
      await tester.drag(
        find.byKey(const ValueKey('virtual_temp_slider')),
        const Offset(220, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('한여름 29도 코디'), findsOneWidget);
      expect(find.text('봄 14도 비 오는 코디'), findsNothing);

      // Tap virtual_temp_plus_button to confirm button advances +1.0°C cleanly
      final labelBeforePlus =
          tester.widget<Text>(find.byKey(const ValueKey('virtual_temp_label'))).data!;
      await tester.tap(find.byKey(const ValueKey('virtual_temp_plus_button')));
      await tester.pumpAndSettle();
      final labelAfterPlus =
          tester.widget<Text>(find.byKey(const ValueKey('virtual_temp_label'))).data!;
      expect(labelAfterPlus, isNot(equals(labelBeforePlus)));

      // Reset back to 14°C using preset chip + minus button, then combine with Rain filter
      final coolChip = find.text('12~16℃ 쌀쌀함');
      await tester.ensureVisible(coolChip);
      await tester.pumpAndSettle();
      await tester.tap(coolChip);
      await tester.pumpAndSettle();
      final rainChip = find.text('Rain');
      await tester.ensureVisible(rainChip);
      await tester.pumpAndSettle();
      await tester.tap(rainChip);
      await tester.pumpAndSettle();

      expect(find.text('봄 14도 비 오는 코디'), findsOneWidget);
      expect(find.text('가을 15도 맑은 코디'), findsNothing);

      // Tap outfit card -> opens detail bottom sheet with layered canvas preview
      await tester.tap(find.text('봄 14도 비 오는 코디'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('outfit_detail_canvas_preview')), findsOneWidget);

      // Tap '코디 수정' -> navigates to OutfitCanvasScreen with saved items
      await tester.ensureVisible(find.text('코디 수정'));
      await tester.tap(find.text('코디 수정'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('outfit_interactive_canvas')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${top.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${bottom.clothesId}')), findsOneWidget);
    });

    testWidgets('rapid virtual temperature updates ignore stale async query results', (tester) async {
      final delayedDao = _DelayedOutfitDao(dbHelper: dbHelper, clock: () => fixedNow);
      final outfitNotifier = OutfitNotifier(dao: delayedDao, loadImmediately: false);

      final outfitWarm = Outfit(
        outfitId: 1,
        name: '늦게 온 30도 코디',
        rating: 5,
        createdAt: DateTime.utc(2026, 11, 18),
        items: const [],
      );
      final outfitCool = Outfit(
        outfitId: 2,
        name: '최신 16도 코디',
        rating: 5,
        createdAt: DateTime.utc(2026, 11, 18),
        items: const [],
      );

      final firstQuery = outfitNotifier.fetchMatchingOutfits(30.0);
      final secondQuery = outfitNotifier.fetchMatchingOutfits(16.0);

      // Newer query completes first
      delayedDao.completers[16.0]!.complete([outfitCool]);
      await secondQuery;
      expect(outfitNotifier.state.weatherMatchingOutfits.single.name, equals('최신 16도 코디'));

      // Stale query completes late -> ignored
      delayedDao.completers[30.0]!.complete([outfitWarm]);
      await firstQuery;
      expect(outfitNotifier.state.weatherMatchingOutfits.single.name, equals('최신 16도 코디'));
    });
  });

  group('W8-04: Responsive Layout, >=48dp Touch Targets & Cross-Screen Canvas Entry', () {
    testWidgets('OutfitCanvasScreen and WeatherOutfitScreen render with zero overflow at 360, 412, 768 widths and 1.0, 1.5 text scales', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '린넨 셔츠');
      final outer = await insertCloth(category: '아우터', subCategory: '코트');

      await outfitDao.insertOutfit(
        name: '반응형 테스트 코디 매우 긴 이름 오버플로우 방지 확인',
        rating: 5,
        items: [OutfitItemInput(clothesId: top.clothesId)],
        weather: OutfitWeatherInfo(
          temperature: 18.0,
          feelsLike: 17.5,
          weatherCondition: 'Clear',
          recordedDate: OutfitWeatherInfo.formatLocalDate(fixedNow),
        ),
      );

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await closetNotifier.fetchClothes();
      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      await outfitNotifier.fetchOutfits();
      final weatherNotifier = makeWeatherNotifier(temp: 18.0);
      await weatherNotifier.fetchWeather();

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final width in [360.0, 412.0, 768.0]) {
        for (final scale in [1.0, 1.5]) {
          tester.view.physicalSize = Size(width, 960);
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 960),
                textScaler: TextScaler.linear(scale),
              ),
              child: buildApp(
                closetNotifier: closetNotifier,
                outfitNotifier: outfitNotifier,
                weatherNotifier: weatherNotifier,
                child: OutfitCanvasScreen(initialItems: [top, outer]),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Canvas overflow at width=$width scale=$scale');

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: Size(width, 960),
                textScaler: TextScaler.linear(scale),
              ),
              child: buildApp(
                closetNotifier: closetNotifier,
                outfitNotifier: outfitNotifier,
                weatherNotifier: weatherNotifier,
                child: const WeatherOutfitScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'WeatherOutfit overflow at width=$width scale=$scale');
        }
      }
    });

    testWidgets('all Week 8 interactive controls meet >= 48x48dp touch target requirements', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '티셔츠');
      final outer = await insertCloth(category: '아우터', subCategory: '자켓');

      await tester.pumpWidget(
        buildApp(
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
          outfitNotifier: OutfitNotifier(dao: outfitDao, loadImmediately: false),
          weatherNotifier: makeWeatherNotifier(load: false),
          child: OutfitCanvasScreen(initialItems: [top, outer]),
        ),
      );
      await tester.pumpAndSettle();

      const canvasKeys = [
        'open_closet_picker_button',
        'layer_send_to_back_button',
        'layer_send_backward_button',
        'layer_bring_forward_button',
        'layer_bring_to_front_button',
        'scale_down_button',
        'scale_up_button',
        'rotate_left_button',
        'rotate_right_button',
        'reset_transform_button',
        'remove_canvas_item_button',
      ];
      for (final keyName in canvasKeys) {
        final size = tester.getSize(find.byKey(ValueKey(keyName)));
        expect(size.width, greaterThanOrEqualTo(48.0), reason: '$keyName width >= 48');
        expect(size.height, greaterThanOrEqualTo(48.0), reason: '$keyName height >= 48');
      }

      await tester.pumpWidget(
        buildApp(
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
          outfitNotifier: OutfitNotifier(dao: outfitDao, loadImmediately: false),
          weatherNotifier: makeWeatherNotifier(load: false),
          child: const WeatherOutfitScreen(),
        ),
      );
      await tester.pumpAndSettle();

      for (final keyName in ['virtual_temp_minus_button', 'virtual_temp_plus_button']) {
        final size = tester.getSize(find.byKey(ValueKey(keyName)));
        expect(size.width, greaterThanOrEqualTo(48.0), reason: '$keyName width >= 48');
        expect(size.height, greaterThanOrEqualTo(48.0), reason: '$keyName height >= 48');
      }
    });

    testWidgets('HomeScreen recommendation card opens OutfitCanvasScreen pre-populated with recommended items', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '옥스포드 셔츠');
      final bottom = await insertCloth(category: '하의', subCategory: '네이비 슬랙스');

      final recNotifier = _FakeRecommendationNotifier(
        RecommendationState(
          todayResult: TodayRecommendationResult(
            status: RecommendationStatus.ready,
            outfits: [
              RecommendedOutfit(
                title: '추천 오피스 룩',
                matchScore: 95,
                top: top,
                bottom: bottom,
                colorHarmony: '조화',
                temperatureAdvice: '적정',
              ),
            ],
            message: '추천 완료',
            referenceTemperature: 20.0,
            temperatureSource: TemperatureSource.manualInput,
          ),
        ),
      );

      await tester.pumpWidget(
        buildApp(
          closetNotifier: ClosetNotifier(dao: clothesDao, loadImmediately: false),
          outfitNotifier: OutfitNotifier(dao: outfitDao, loadImmediately: false),
          weatherNotifier: makeWeatherNotifier(load: false),
          recommendationNotifier: recNotifier,
          child: const HomeScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final openCanvasBtn = find.byKey(const ValueKey('open_canvas_from_rec_0'));
      await tester.ensureVisible(openCanvasBtn);
      await tester.tap(openCanvasBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('outfit_interactive_canvas')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${top.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${bottom.clothesId}')), findsOneWidget);
    });
  });

  group('W8-05: End-to-End Week 8 Scenario (Closet Selection -> Canvas Drag/Layer/Save -> Weather Slider -> Edit)', () {
    testWidgets('full Week 8 flow across ClosetScreen, OutfitCanvasScreen, and WeatherOutfitScreen', (tester) async {
      final top = await insertCloth(category: '상의', subCategory: '체크 셔츠');
      final outer = await insertCloth(category: '아우터', subCategory: '가디건');

      final closetNotifier = ClosetNotifier(dao: clothesDao, loadImmediately: false);
      await closetNotifier.fetchClothes();
      final outfitNotifier = OutfitNotifier(dao: outfitDao, loadImmediately: false);
      final weatherNotifier = makeWeatherNotifier(temp: 16.0);
      await weatherNotifier.fetchWeather();

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        buildApp(
          navigatorKey: navKey,
          closetNotifier: closetNotifier,
          outfitNotifier: outfitNotifier,
          weatherNotifier: weatherNotifier,
          child: const ClosetScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Select items across categories in ClosetScreen
      await tester.tap(find.byTooltip('코디 선택'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TagChip, '상의'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('cloth_card_select_${top.clothesId}')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TagChip, '아우터'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('cloth_card_select_${outer.clothesId}')));
      await tester.pumpAndSettle();

      // 2. Open OutfitCanvasScreen from selection bar
      await tester.tap(find.byKey(const ValueKey('open_canvas_from_selection_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('outfit_interactive_canvas')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${top.clothesId}')), findsOneWidget);
      expect(find.byKey(ValueKey('canvas_item_${outer.clothesId}')), findsOneWidget);

      // 3. Drag top, adjust scale, and save with fresh weather (16.0°C)
      await tester.tap(find.byKey(ValueKey('canvas_item_${top.clothesId}')));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(ValueKey('canvas_item_${top.clothesId}')), const Offset(-40, 20));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('scale_up_button')));
      await tester.tap(find.byKey(const ValueKey('scale_up_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '코디 이름'),
        'E2E 캔버스 가디건 룩',
      );
      final saveBtn = find.widgetWithText(ElevatedButton, '코디 저장하기');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Returned to ClosetScreen cleanly and selection mode cleared
      expect(find.text('내 디지털 옷장'), findsOneWidget);

      // 4. Open WeatherOutfitScreen and use virtual temperature slider near 16°C (18 - 1 = 17°C ±3.5 covers 16°C)
      navKey.currentState!.push(
        MaterialPageRoute(builder: (_) => const WeatherOutfitScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('virtual_temp_minus_button')));
      await tester.pumpAndSettle();
      expect(find.text('E2E 캔버스 가디건 룩'), findsOneWidget);

      // 5. Open detail preview & edit in canvas, verify weather snapshot remains 16.0°C
      await tester.tap(find.text('E2E 캔버스 가디건 룩'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('outfit_detail_canvas_preview')), findsOneWidget);
      await tester.ensureVisible(find.text('코디 수정'));
      await tester.tap(find.text('코디 수정'));
      await tester.pumpAndSettle();

      expect(find.textContaining('저장 당시 날씨 스냅샷 보존: 16.0°C'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(OutfitCanvasScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();
      final updateBtn = find.widgetWithText(ElevatedButton, '코디 수정 완료');
      await tester.ensureVisible(updateBtn);
      await tester.pumpAndSettle();
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      final persisted = (await outfitDao.getAllOutfits()).single;
      expect(persisted.weather!.temperature, equals(16.0));
      final persistedTop = persisted.items.firstWhere(
        (e) => e.clothes.clothesId == top.clothesId,
      );
      expect(persistedTop.scale, closeTo(1.1, 1e-2));
      expect(persistedTop.hasCanvasTransform, isTrue);
    });

    test('ApiService.normalizeBaseUrl ensures /api/v1 suffix without doubling', () {
      expect(ApiService.normalizeBaseUrl('http://127.0.0.1:8000'), 'http://127.0.0.1:8000/api/v1');
      expect(ApiService.normalizeBaseUrl('http://127.0.0.1:8000/'), 'http://127.0.0.1:8000/api/v1');
      expect(ApiService.normalizeBaseUrl('http://10.0.2.2:8000/api/v1'), 'http://10.0.2.2:8000/api/v1');
      expect(ApiService.normalizeBaseUrl('http://10.0.2.2:8000/api/v1/'), 'http://10.0.2.2:8000/api/v1');
    });
  });
}
