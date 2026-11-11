import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/home_screen.dart';
import 'package:smart_closet/services/recommendation/recommendation_engine.dart';

class BenchmarkClothesDao extends ClothesDao {
  final List<ClothesItem> items;
  BenchmarkClothesDao(this.items);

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
}

class BenchmarkOutfitDao extends OutfitDao {
  final List<Outfit> outfits;
  BenchmarkOutfitDao(this.outfits);

  @override
  Future<List<Outfit>> getAllOutfits() async {
    return List.from(outfits);
  }
}

class BenchmarkStats {
  final String label;
  final int count;
  final int candidateCount;
  final double medianMs;
  final double p95Ms;
  final double maxMs;
  final double meanMs;

  BenchmarkStats({
    required this.label,
    required this.count,
    required this.candidateCount,
    required this.medianMs,
    required this.p95Ms,
    required this.maxMs,
    required this.meanMs,
  });

  @override
  String toString() {
    return '$label (N=$count, candidates=$candidateCount): '
        'median=${medianMs.toStringAsFixed(3)}ms, '
        'p95=${p95Ms.toStringAsFixed(3)}ms, '
        'max=${maxMs.toStringAsFixed(3)}ms, '
        'mean=${meanMs.toStringAsFixed(3)}ms';
  }
}

BenchmarkStats computeStats(
    String label, int candidateCount, List<double> durationsMs) {
  final sorted = List<double>.from(durationsMs)..sort();
  final count = sorted.length;
  final median = sorted[(count * 0.50).floor()];
  final p95 = sorted[(count * 0.95).floor()];
  final max = sorted.last;
  final mean = sorted.reduce((a, b) => a + b) / count;

  return BenchmarkStats(
    label: label,
    count: count,
    candidateCount: candidateCount,
    medianMs: median,
    p95Ms: p95,
    maxMs: max,
    meanMs: mean,
  );
}

ClothesItem _makeItem({
  required int id,
  required String category,
  required String subCategory,
  required String colorHex,
  required String color,
  required String season,
}) {
  return ClothesItem(
    clothesId: id,
    category: category,
    subCategory: subCategory,
    imagePath: 'uploads/clothes_$id.png',
    colorHex: colorHex,
    color: color,
    season: season,
    createdAt: DateTime(2026, 11, 1, 12, 0),
  );
}

/// Generates a deterministic 15-item closet:
/// 6 Tops, 6 Bottoms, 3 Outers.
List<ClothesItem> buildFixed15Closet() {
  return [
    // 6 Tops
    _makeItem(
        id: 1,
        category: '상의',
        subCategory: '반팔 티셔츠',
        colorHex: '#F5F5F5',
        color: 'White',
        season: '여름'),
    _makeItem(
        id: 2,
        category: '상의',
        subCategory: '린넨 셔츠',
        colorHex: '#141E46',
        color: 'Navy',
        season: '여름'),
    _makeItem(
        id: 3,
        category: '상의',
        subCategory: '옥스포드 셔츠',
        colorHex: '#87CEEB',
        color: 'SkyBlue',
        season: '봄, 가을'),
    _makeItem(
        id: 4,
        category: '상의',
        subCategory: '맨투맨',
        colorHex: '#808080',
        color: 'Gray',
        season: '봄, 가을'),
    _makeItem(
        id: 5,
        category: '상의',
        subCategory: '울 니트',
        colorHex: '#E1CDAA',
        color: 'Beige',
        season: '가을, 겨울'),
    _makeItem(
        id: 6,
        category: '상의',
        subCategory: '터틀넥',
        colorHex: '#1E1E1E',
        color: 'Black',
        season: '겨울'),

    // 6 Bottoms
    _makeItem(
        id: 7,
        category: '하의',
        subCategory: '슬랙스',
        colorHex: '#1E1E1E',
        color: 'Black',
        season: '사계절'),
    _makeItem(
        id: 8,
        category: '하의',
        subCategory: '치노 팬츠',
        colorHex: '#E1CDAA',
        color: 'Beige',
        season: '봄, 가을'),
    _makeItem(
        id: 9,
        category: '하의',
        subCategory: '데님 팬츠',
        colorHex: '#2864C8',
        color: 'Blue',
        season: '사계절'),
    _makeItem(
        id: 10,
        category: '하의',
        subCategory: '린넨 반바지',
        colorHex: '#F5F5F5',
        color: 'White',
        season: '여름'),
    _makeItem(
        id: 11,
        category: '하의',
        subCategory: '카고 팬츠',
        colorHex: '#6B7A3C',
        color: 'Khaki',
        season: '봄, 가을'),
    _makeItem(
        id: 12,
        category: '하의',
        subCategory: '기모 슬랙스',
        colorHex: '#36454F',
        color: 'Charcoal',
        season: '겨울'),

    // 3 Outers
    _makeItem(
        id: 13,
        category: '아우터',
        subCategory: '블레이저',
        colorHex: '#141E46',
        color: 'Navy',
        season: '봄, 가을'),
    _makeItem(
        id: 14,
        category: '아우터',
        subCategory: '가디건',
        colorHex: '#784628',
        color: 'Brown',
        season: '봄, 가을'),
    _makeItem(
        id: 15,
        category: '아우터',
        subCategory: '숏패딩',
        colorHex: '#1E1E1E',
        color: 'Black',
        season: '겨울'),
  ];
}

/// Generates a deterministic 50-item closet:
/// 20 Tops, 18 Bottoms, 12 Outers.
List<ClothesItem> buildFixed50Closet() {
  final items = <ClothesItem>[];
  int id = 1;

  final topPalettes = [
    ('#F5F5F5', 'White', '반팔 티셔츠', '여름'),
    ('#1E1E1E', 'Black', '반팔 티셔츠', '여름'),
    ('#141E46', 'Navy', '린넨 셔츠', '여름'),
    ('#87CEEB', 'SkyBlue', '스트라이프 셔츠', '여름'),
    ('#228B22', 'Green', '피케 티셔츠', '여름'),
    ('#C82828', 'Red', '그래픽 티셔츠', '여름'),
    ('#E1CDAA', 'Beige', '옥스포드 셔츠', '봄, 가을'),
    ('#808080', 'Gray', '맨투맨', '봄, 가을'),
    ('#141E46', 'Navy', '후드 티셔츠', '봄, 가을'),
    ('#36454F', 'Charcoal', '와플 롱슬리브', '봄, 가을'),
    ('#784628', 'Brown', '스웨트셔츠', '봄, 가을'),
    ('#6B7A3C', 'Khaki', '밀리터리 셔츠', '봄, 가을'),
    ('#FFD700', 'Yellow', '캐주얼 셔츠', '봄, 가을'),
    ('#FFB6C1', 'Pink', '옥스포드 셔츠', '봄, 가을'),
    ('#E1CDAA', 'Beige', '울 니트', '가을, 겨울'),
    ('#141E46', 'Navy', '케이블 니트', '가을, 겨울'),
    ('#808080', 'Gray', '캐시미어 니트', '겨울'),
    ('#1E1E1E', 'Black', '모크넥 니트', '겨울'),
    ('#36454F', 'Charcoal', '터틀넥', '겨울'),
    ('#F5F5DC', 'Ivory', '기모 맨투맨', '겨울'),
  ];

  for (final (hex, color, sub, season) in topPalettes) {
    items.add(_makeItem(
        id: id++,
        category: '상의',
        subCategory: sub,
        colorHex: hex,
        color: color,
        season: season));
  }

  final bottomPalettes = [
    ('#1E1E1E', 'Black', '슬림 슬랙스', '사계절'),
    ('#36454F', 'Charcoal', '와이드 슬랙스', '사계절'),
    ('#808080', 'Gray', '테이퍼드 슬랙스', '사계절'),
    ('#141E46', 'Navy', '치노 팬츠', '봄, 가을'),
    ('#E1CDAA', 'Beige', '코튼 치노 팬츠', '봄, 가을'),
    ('#784628', 'Brown', '코듀로이 팬츠', '가을, 겨울'),
    ('#6B7A3C', 'Khaki', '카고 팬츠', '봄, 가을'),
    ('#2864C8', 'Blue', '스트레이트 데님', '사계절'),
    ('#141E46', 'Navy', '생지 데님', '사계절'),
    ('#87CEEB', 'SkyBlue', '연청 데님', '봄, 여름'),
    ('#1E1E1E', 'Black', '블랙진', '사계절'),
    ('#808080', 'Gray', '그레이진', '사계절'),
    ('#F5F5F5', 'White', '화이트 코튼 팬츠', '봄, 여름'),
    ('#F5F5F5', 'White', '린넨 반바지', '여름'),
    ('#E1CDAA', 'Beige', '버뮤다 반바지', '여름'),
    ('#141E46', 'Navy', '이지 숏팬츠', '여름'),
    ('#1E1E1E', 'Black', '기모 조거팬츠', '겨울'),
    ('#36454F', 'Charcoal', '울 트위드 슬랙스', '겨울'),
  ];

  for (final (hex, color, sub, season) in bottomPalettes) {
    items.add(_makeItem(
        id: id++,
        category: '하의',
        subCategory: sub,
        colorHex: hex,
        color: color,
        season: season));
  }

  final outerPalettes = [
    ('#141E46', 'Navy', '울 테일러드 블레이저', '봄, 가을'),
    ('#1E1E1E', 'Black', '싱글 블레이저', '봄, 가을'),
    ('#808080', 'Gray', '체크 자켓', '봄, 가을'),
    ('#784628', 'Brown', '트러커 자켓', '봄, 가을'),
    ('#6B7A3C', 'Khaki', '바람막이 자켓', '봄, 가을'),
    ('#E1CDAA', 'Beige', '트렌치 코트', '봄, 가을'),
    ('#141E46', 'Navy', '브이넥 가디건', '봄, 가을'),
    ('#784628', 'Brown', '쇼울칼라 가디건', '가을, 겨울'),
    ('#36454F', 'Charcoal', '싱글 울 코트', '겨울'),
    ('#1E1E1E', 'Black', '롱패딩', '겨울'),
    ('#808080', 'Gray', '숏패딩', '겨울'),
    ('#6B7A3C', 'Khaki', '헤비 야상 점퍼', '겨울'),
  ];

  for (final (hex, color, sub, season) in outerPalettes) {
    items.add(_makeItem(
        id: id++,
        category: '아우터',
        subCategory: sub,
        colorHex: hex,
        color: color,
        season: season));
  }

  return items;
}

List<Outfit> buildSampleOutfits(List<ClothesItem> items) {
  if (items.length < 5) return [];
  return [
    Outfit(
      outfitId: 101,
      name: '단정한 출근룩',
      rating: 5,
      createdAt: DateTime(2026, 11, 2),
      items: [
        OutfitItem(clothes: items[0]),
        OutfitItem(clothes: items[6]),
      ],
    ),
    Outfit(
      outfitId: 102,
      name: '주말 외출룩',
      rating: 4,
      createdAt: DateTime(2026, 11, 3),
      items: [
        OutfitItem(clothes: items[1]),
        OutfitItem(clothes: items[7]),
      ],
    ),
  ];
}

void main() {
  const engine = RecommendationEngine();
  const warmupIterations = 20;
  const benchmarkIterations = 200;

  group('Recommendation Engine Benchmark (15 & 50 items)', () {
    test('15-item closet: pure engine calculation timing (warmup 20, runs 200)',
        () {
      final closet = buildFixed15Closet();
      final outfits = buildSampleOutfits(closet);

      // Warmup 20 runs
      for (int i = 0; i < warmupIterations; i++) {
        engine.recommendToday(
          closetItems: closet,
          outfits: outfits,
          temperature: 18.0,
          temperatureSource: TemperatureSource.freshWeather,
          limit: 3,
        );
      }

      // Benchmark 200 runs
      final durationsMs = <double>[];
      int candidateCount = 0;

      for (int i = 0; i < benchmarkIterations; i++) {
        final sw = Stopwatch()..start();
        final res = engine.recommendToday(
          closetItems: closet,
          outfits: outfits,
          temperature: 18.0,
          temperatureSource: TemperatureSource.freshWeather,
          limit: 3,
        );
        sw.stop();
        durationsMs.add(sw.elapsedMicroseconds / 1000.0);
        candidateCount = res.candidateCount;
      }

      final stats = computeStats(
          '15-item engine recommendToday (18°C)', candidateCount, durationsMs);
      debugPrint('BENCHMARK_RESULT: $stats');

      // Assert that 15-item calculation is under 50ms p95
      expect(stats.p95Ms, lessThan(50.0));
      expect(stats.medianMs, lessThan(10.0));
    });

    test(
        '50-item closet: pure engine calculation timing (warmup 20, runs 200) - Target p95 <= 50ms',
        () {
      final closet = buildFixed50Closet();
      expect(closet.length, 50);
      final outfits = buildSampleOutfits(closet);

      // Warmup 20 runs
      for (int i = 0; i < warmupIterations; i++) {
        engine.recommendToday(
          closetItems: closet,
          outfits: outfits,
          temperature:
              18.0, // [17, 23): evaluates with & without outers -> 20*18 + 20*18*12 = 360 + 4320 = 4680 combinations
          temperatureSource: TemperatureSource.freshWeather,
          limit: 3,
        );
      }

      // Benchmark 200 runs
      final durationsMs = <double>[];
      int candidateCount = 0;

      for (int i = 0; i < benchmarkIterations; i++) {
        final sw = Stopwatch()..start();
        final res = engine.recommendToday(
          closetItems: closet,
          outfits: outfits,
          temperature: 18.0,
          temperatureSource: TemperatureSource.freshWeather,
          limit: 3,
        );
        sw.stop();
        durationsMs.add(sw.elapsedMicroseconds / 1000.0);
        candidateCount = res.candidateCount;
      }

      final stats = computeStats(
          '50-item engine recommendToday (18°C worst-case outer branching)',
          candidateCount,
          durationsMs);
      debugPrint('BENCHMARK_RESULT: $stats');

      // Verify 50-item worst-case (4,680 candidates) meets the <= 50ms p95 target
      expect(stats.p95Ms, lessThan(50.0),
          reason: '50-item recommendation p95 must be <= 50ms');
    });

    test('50-item closet: 1:1 pair calculation timing (warmup 20, runs 200)',
        () {
      final closet = buildFixed50Closet();
      final outfits = buildSampleOutfits(closet);

      // Warmup 20 runs
      for (int i = 0; i < warmupIterations; i++) {
        engine.recommendPairs(
          targetClothesId: 1, // Top
          closetItems: closet,
          outfits: outfits,
          temperature: 18.0,
          limit: 8,
        );
      }

      final durationsMs = <double>[];
      int pairCount = 0;

      for (int i = 0; i < benchmarkIterations; i++) {
        final sw = Stopwatch()..start();
        final res = engine.recommendPairs(
          targetClothesId: 1,
          closetItems: closet,
          outfits: outfits,
          temperature: 18.0,
          limit: 8,
        );
        sw.stop();
        durationsMs.add(sw.elapsedMicroseconds / 1000.0);
        pairCount = res.pairs.length;
      }

      final stats = computeStats(
          '50-item pairing recommendPairs', pairCount, durationsMs);
      debugPrint('BENCHMARK_RESULT: $stats');

      expect(stats.p95Ms, lessThan(10.0));
    });
  });

  group('UI First-Frame Render Latency Benchmark (Desktop Test Runner)', () {
    testWidgets(
        'HomeScreen initial recommendation first frame render latency (15 items)',
        (tester) async {
      final closet = buildFixed15Closet();
      final outfits = buildSampleOutfits(closet);

      final clothesDao = BenchmarkClothesDao(closet);
      final outfitDao = BenchmarkOutfitDao(outfits);

      final renderDurations = <double>[];

      // Measure 10 runs of widget tree construction & initial data pump
      for (int i = 0; i < 10; i++) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final sw = Stopwatch()..start();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              clothesDaoProvider.overrideWithValue(clothesDao),
              outfitDaoProvider.overrideWithValue(outfitDao),
              weatherProvider.overrideWith(
                (ref) => WeatherNotifier(loadImmediately: false),
              ),
              closetProvider.overrideWith(
                (ref) =>
                    ClosetNotifier(dao: clothesDao, loadImmediately: false),
              ),
              outfitProvider.overrideWith(
                (ref) => OutfitNotifier(dao: outfitDao, loadImmediately: false),
              ),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.textContaining('/40 · 색상'), findsWidgets);
        sw.stop();
        renderDurations.add(sw.elapsedMicroseconds / 1000.0);
      }

      final stats = computeStats(
          'HomeScreen UI First-Frame (15 items, Desktop)', 3, renderDurations);
      debugPrint('BENCHMARK_RESULT: $stats');
      expect(stats.medianMs, greaterThan(0.0));
    });

    testWidgets(
        'HomeScreen initial recommendation first frame render latency (50 items)',
        (tester) async {
      final closet = buildFixed50Closet();
      final outfits = buildSampleOutfits(closet);

      final clothesDao = BenchmarkClothesDao(closet);
      final outfitDao = BenchmarkOutfitDao(outfits);

      final renderDurations = <double>[];

      for (int i = 0; i < 10; i++) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final sw = Stopwatch()..start();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              clothesDaoProvider.overrideWithValue(clothesDao),
              outfitDaoProvider.overrideWithValue(outfitDao),
              weatherProvider.overrideWith(
                (ref) => WeatherNotifier(loadImmediately: false),
              ),
              closetProvider.overrideWith(
                (ref) =>
                    ClosetNotifier(dao: clothesDao, loadImmediately: false),
              ),
              outfitProvider.overrideWith(
                (ref) => OutfitNotifier(dao: outfitDao, loadImmediately: false),
              ),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.textContaining('/40 · 색상'), findsWidgets);
        sw.stop();
        renderDurations.add(sw.elapsedMicroseconds / 1000.0);
      }

      final stats = computeStats(
          'HomeScreen UI First-Frame (50 items, Desktop)', 3, renderDurations);
      debugPrint('BENCHMARK_RESULT: $stats');
      expect(stats.medianMs, greaterThan(0.0));
    });
  });

  group('Offline & App Cold Restart Flow Verification', () {
    test(
        'Simulated app restart with zero network access produces offline recommendations',
        () async {
      final closet = buildFixed15Closet();
      final outfits = buildSampleOutfits(closet);

      final clothesDao = BenchmarkClothesDao(closet);
      final outfitDao = BenchmarkOutfitDao(outfits);

      // Cold start: Weather is null (no GPS / no API key / offline airplane mode)
      final notifier = RecommendationNotifier(
        clothesDao: clothesDao,
        outfitDao: outfitDao,
        loadImmediately: false,
      );

      expect(notifier.state.todayResult, isNull);

      await notifier.refreshRecommendations();

      // Recommendation successfully calculated locally without internet
      expect(notifier.state.isLoading, isFalse);
      expect(notifier.state.errorMessage, isNull);
      expect(notifier.state.todayResult, isNotNull);
      expect(notifier.state.todayResult!.status, RecommendationStatus.ready);
      expect(notifier.state.todayResult!.temperatureSource,
          TemperatureSource.none);
      expect(notifier.state.todayResult!.referenceTemperature, isNull);
      expect(notifier.state.todayResult!.outfits.length, 3);
      expect(notifier.state.todayResult!.outfits.first.breakdown.weatherScore,
          50.0);
    });
  });
}
