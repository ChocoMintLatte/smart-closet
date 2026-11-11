import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';

class InMemoryClothesDao extends ClothesDao {
  List<ClothesItem> items;
  String? lastQueriedCategory;
  int getAllCalls = 0;

  InMemoryClothesDao({List<ClothesItem>? initialItems})
      : items = initialItems ?? [];

  @override
  Future<List<ClothesItem>> getAll({
    String? category,
    String? season,
    String? color,
  }) async {
    getAllCalls++;
    lastQueriedCategory = category;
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

class InMemoryOutfitDao extends OutfitDao {
  List<Outfit> outfits;
  int getAllCalls = 0;

  InMemoryOutfitDao({List<Outfit>? initialOutfits})
      : outfits = initialOutfits ?? [];

  @override
  Future<List<Outfit>> getAllOutfits() async {
    getAllCalls++;
    return List.from(outfits);
  }
}

class ControlledDelayClothesDao extends ClothesDao {
  final List<Completer<List<ClothesItem>>> completers = [];

  @override
  Future<List<ClothesItem>> getAll({
    String? category,
    String? season,
    String? color,
  }) {
    final c = Completer<List<ClothesItem>>();
    completers.add(c);
    return c.future;
  }
}

WeatherData createSampleWeather({
  required double temperature,
  required DateTime fetchedAt,
}) {
  return WeatherData(
    temperature: temperature,
    feelsLike: temperature - 1.0,
    weatherCondition: 'Clear',
    description: '맑음',
    temperatureBracket: '선선한 봄/가을',
    recommendedCategories: ['자켓', '가디건'],
    humidity: 50,
    windSpeed: 2.5,
    fetchedAt: fetchedAt,
    isDefaultLocation: false,
  );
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
  TestWidgetsFlutterBinding.ensureInitialized();
  late InMemoryClothesDao clothesDao;
  late InMemoryOutfitDao outfitDao;
  late List<ClothesItem> sampleItems;
  final fixedClock = DateTime(2026, 11, 4, 12, 0, 0);

  setUp(() {
    sampleItems = [
      makeItem(
        id: 1,
        category: '상의',
        subCategory: '린넨 셔츠',
        colorHex: '#141E46', // Navy
        color: 'Navy',
        season: '여름',
      ),
      makeItem(
        id: 2,
        category: '상의',
        subCategory: '화이트 티셔츠',
        colorHex: '#F5F5F5', // White
        color: 'White',
        season: '여름',
      ),
      makeItem(
        id: 3,
        category: '하의',
        subCategory: '슬랙스',
        colorHex: '#1E1E1E', // Black
        color: 'Black',
        season: '사계절',
      ),
      makeItem(
        id: 4,
        category: '하의',
        subCategory: '베이지 치노',
        colorHex: '#E1CDAA', // Beige
        color: 'Beige',
        season: '봄, 가을',
      ),
      makeItem(
        id: 5,
        category: '아우터',
        subCategory: '블레이저',
        colorHex: '#141E46', // Navy
        color: 'Navy',
        season: '봄, 가을',
      ),
    ];

    clothesDao = InMemoryClothesDao(initialItems: sampleItems);
    outfitDao = InMemoryOutfitDao(initialOutfits: []);
  });

  group('RecommendationNotifier & Provider Contract Tests', () {
    test('UI filter does not restrict recommendationProvider (unfiltered whole closet)', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // Verify that refreshRecommendations requests ALL clothes without category filter
      await notifier.refreshRecommendations();

      expect(notifier.state.isLoading, isFalse);
      expect(clothesDao.lastQueriedCategory, isNull);
      expect(notifier.state.todayResult, isNotNull);
      expect(notifier.state.todayResult!.status, RecommendationStatus.ready);
      expect(notifier.state.todayResult!.hasRecommendations, isTrue);

      // Tops and bottoms are present in the resulting outfits even if a UI filter had been set
      final topRec = notifier.state.todayResult!.outfits.first;
      expect(topRec.top, isNotNull);
      expect(topRec.bottom, isNotNull);
      expect(topRec.items.length, greaterThanOrEqualTo(2));
    });

    test('Riverpod integration: UI filter does not trigger recommendation re-computation', () async {
      final container = ProviderContainer(
        overrides: [
          clothesDaoProvider.overrideWithValue(clothesDao),
          outfitDaoProvider.overrideWithValue(outfitDao),
          weatherProvider.overrideWith(
            (ref) => WeatherNotifier(loadImmediately: false),
          ),
          closetProvider.overrideWith(
            (ref) => ClosetNotifier(dao: clothesDao, loadImmediately: false),
          ),
          outfitProvider.overrideWith(
            (ref) => OutfitNotifier(dao: outfitDao, loadImmediately: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Initial read triggers initial recommendation load
      final recNotifier = container.read(recommendationProvider.notifier);
      await recNotifier.refreshRecommendations();
      final initialVersion = container.read(recommendationProvider).calculationVersion;

      // Applying a UI filter in ClosetNotifier
      await container.read(closetProvider.notifier).fetchClothes(category: '하의');
      expect(container.read(closetProvider).selectedCategory, '하의');
      expect(container.read(closetProvider).items.every((i) => i.category == '하의'), isTrue);

      final recState = container.read(recommendationProvider);
      expect(recState.errorMessage, isNull);
      expect(recState.todayResult, isNotNull);
      expect(recState.calculationVersion, initialVersion);
      expect(recState.todayResult!.outfits.first.top, isNotNull);
    });

    test('Generation ID (_requestId) prevents stale async response from overwriting newer state', () async {
      final controlledDao = ControlledDelayClothesDao();
      final notifier = RecommendationNotifier(
        clothesDao: controlledDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // Launch request 1 (slow)
      final future1 = notifier.refreshRecommendations();
      expect(controlledDao.completers.length, 1);

      // Launch request 2 (fast)
      final future2 = notifier.refreshRecommendations();
      expect(controlledDao.completers.length, 2);

      // Complete request 2 first with valid clothes
      controlledDao.completers[1].complete(sampleItems);
      await future2;

      expect(notifier.state.todayResult, isNotNull);
      expect(notifier.state.todayResult!.hasRecommendations, isTrue);
      final finalResult = notifier.state.todayResult;

      // Complete request 1 later with empty list
      controlledDao.completers[0].complete([]);
      await future1;

      // State MUST remain request 2's result, not superseded by request 1's empty list
      expect(notifier.state.todayResult, same(finalResult));
      expect(notifier.state.todayResult!.hasRecommendations, isTrue);
    });

    test('Temperature source transitions: fresh, stale status, expired TTL, none, manual', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // 1. None: when no weather is supplied
      final (temp1, src1) = notifier.resolveEffectiveTemperature();
      expect(temp1, isNull);
      expect(src1, TemperatureSource.none);

      // 2. Fresh weather: recent fetch, status success
      final freshWeather = createSampleWeather(
        temperature: 21.0,
        fetchedAt: fixedClock.subtract(const Duration(minutes: 5)),
      );
      final freshState = WeatherState(
        status: WeatherLoadStatus.success,
        currentWeather: freshWeather,
      );
      final (temp2, src2) = notifier.resolveEffectiveTemperature(weatherState: freshState);
      expect(temp2, 21.0);
      expect(src2, TemperatureSource.freshWeather);

      // 3. Stale weather: weather has status stale
      final staleState = WeatherState(
        status: WeatherLoadStatus.stale,
        currentWeather: freshWeather,
      );
      final (temp3, src3) = notifier.resolveEffectiveTemperature(weatherState: staleState);
      expect(temp3, 21.0);
      expect(src3, TemperatureSource.staleWeather);

      // 4. Stale weather: weather is older than 30-minute default TTL
      final expiredWeather = createSampleWeather(
        temperature: 19.5,
        fetchedAt: fixedClock.subtract(const Duration(minutes: 35)),
      );
      final expiredState = WeatherState(
        status: WeatherLoadStatus.success,
        currentWeather: expiredWeather,
      );
      final (temp4, src4) = notifier.resolveEffectiveTemperature(weatherState: expiredState);
      expect(temp4, 19.5);
      expect(src4, TemperatureSource.staleWeather);

      // 5. Manual input: overrides weather
      await notifier.setManualTemperature(26.0, weatherState: freshState);
      final (temp5, src5) = notifier.resolveEffectiveTemperature(weatherState: freshState);
      expect(temp5, 26.0);
      expect(src5, TemperatureSource.manualInput);
      expect(notifier.state.isUsingManualTemperature, isTrue);
    });

    test('Manual temperature is not silently overwritten by incoming weather updates, reverts on useCurrentWeather', () async {
      final initialWeather = createSampleWeather(
        temperature: 15.0,
        fetchedAt: fixedClock,
      );
      final initialWeatherState = WeatherState(
        status: WeatherLoadStatus.success,
        currentWeather: initialWeather,
      );

      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
        initialWeatherState: initialWeatherState,
      );

      // Set manual temperature to 24.5
      await notifier.setManualTemperature(24.5);
      expect(notifier.state.isUsingManualTemperature, isTrue);
      expect(notifier.state.manualTemperature, 24.5);
      expect(notifier.state.todayResult!.temperatureSource, TemperatureSource.manualInput);
      expect(notifier.state.todayResult!.referenceTemperature, 24.5);

      // Weather update arrives with 10.0°C
      final newWeather = createSampleWeather(
        temperature: 10.0,
        fetchedAt: fixedClock.add(const Duration(minutes: 10)),
      );
      final newWeatherState = WeatherState(
        status: WeatherLoadStatus.success,
        currentWeather: newWeather,
      );
      notifier.onWeatherChanged(newWeatherState);

      // Manual temperature MUST persist without silent overwrite
      expect(notifier.state.isUsingManualTemperature, isTrue);
      expect(notifier.state.manualTemperature, 24.5);
      expect(notifier.state.todayResult!.temperatureSource, TemperatureSource.manualInput);
      expect(notifier.state.todayResult!.referenceTemperature, 24.5);

      // Explicitly revert to current weather
      await notifier.useCurrentWeather();
      expect(notifier.state.isUsingManualTemperature, isFalse);
      expect(notifier.state.manualTemperature, isNull);
      expect(notifier.state.todayResult!.temperatureSource, TemperatureSource.freshWeather);
      expect(notifier.state.todayResult!.referenceTemperature, 10.0);
    });

    test('OOTD rating updates shift candidate recommendation scores', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // Initially no OOTD history -> all items have user score = 50.0
      await notifier.refreshRecommendations();
      final initialTop = notifier.state.todayResult!.outfits.first;
      expect(initialTop.breakdown.userScore, 50.0);

      // Add high 5-star rating for white shirt (id=2) and black slacks (id=3)
      outfitDao.outfits = [
        Outfit(
          outfitId: 100,
          name: '완벽한 하루',
          rating: 5,
          createdAt: fixedClock,
          items: [
            OutfitItem(clothes: sampleItems[1]), // White shirt (id=2)
            OutfitItem(clothes: sampleItems[2]), // Black slacks (id=3)
          ],
        ),
      ];

      await notifier.refreshRecommendations();
      final updatedTop = notifier.state.todayResult!.outfits.first;

      // Outfit containing id 2 and 3 should now have high userScore (100.0)
      expect(updatedTop.top!.clothesId, 2);
      expect(updatedTop.bottom!.clothesId, 3);
      expect(updatedTop.breakdown.userScore, 100.0);
      expect(updatedTop.rawTotalScore, greaterThan(initialTop.rawTotalScore));
    });

    test('1:1 pair recommendations handle valid pairing, missing candidates, and unsupported category', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // 1. Valid pairing for top (id=1): expects compatible bottoms and outers
      final pairResult = await notifier.getPairRecommendations(1);
      expect(pairResult.status, PairingStatus.ready);
      expect(pairResult.targetItem!.clothesId, 1);
      expect(pairResult.pairs, isNotEmpty);
      expect(pairResult.pairs.every((p) => p.item.clothesId != 1), isTrue);
      expect(
        pairResult.pairs.every((p) => p.item.category == '하의' || p.item.category == '아우터'),
        isTrue,
      );

      // 2. Target not found
      final missingResult = await notifier.getPairRecommendations(999);
      expect(missingResult.status, PairingStatus.targetNotFound);

      // 3. Unsupported category (shoes / accessories)
      clothesDao.items.add(
        makeItem(id: 99, category: '신발', subCategory: '스니커즈'),
      );
      final unsupportedResult = await notifier.getPairRecommendations(99);
      expect(unsupportedResult.status, PairingStatus.unsupportedCategory);
    });

    test('Zero network calls: engine runs completely offline with local DAOs', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      await notifier.refreshRecommendations();
      expect(notifier.state.errorMessage, isNull);
      expect(notifier.state.todayResult, isNotNull);
      expect(clothesDao.getAllCalls, greaterThanOrEqualTo(1));
      expect(outfitDao.getAllCalls, greaterThanOrEqualTo(1));
    });

    test('Deleting target or paired item clears or updates activePairingResult without zombie items', () async {
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        clock: () => fixedClock,
        loadImmediately: false,
      );

      // Query pairing for top id=1
      final initialPair = await notifier.getPairRecommendations(1);
      expect(initialPair.status, PairingStatus.ready);
      expect(notifier.state.activePairingTargetId, 1);
      expect(notifier.state.activePairingResult, isNotNull);
      expect(
        notifier.state.activePairingResult!.pairs.any((p) => p.item.clothesId == 3),
        isTrue,
      );

      // Delete a paired bottom (id=3) and refresh -> paired item 3 is gone
      await clothesDao.delete(3);
      await notifier.refreshRecommendations();
      expect(notifier.state.activePairingTargetId, 1);
      expect(
        notifier.state.activePairingResult!.pairs.any((p) => p.item.clothesId == 3),
        isFalse,
      );

      // Delete target item (id=1) and refresh -> activePairingResult is cleared
      await clothesDao.delete(1);
      await notifier.refreshRecommendations();
      expect(notifier.state.activePairingTargetId, isNull);
      expect(notifier.state.activePairingResult, isNull);
    });
  });
}
