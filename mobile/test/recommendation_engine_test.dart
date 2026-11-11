import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/services/recommendation/color_harmony_service.dart';
import 'package:smart_closet/services/recommendation/recommendation_engine.dart';
import 'package:smart_closet/services/recommendation/temperature_suitability.dart';

ClothesItem _cloth({
  required int id,
  required String category,
  String? subCategory,
  String? color = 'Navy',
  String? colorHex = '#141E46',
  String? season = '사계절',
}) {
  return ClothesItem(
    clothesId: id,
    imagePath: 'clothes/$id.jpg',
    category: category,
    subCategory: subCategory,
    color: color,
    colorHex: colorHex,
    season: season,
    createdAt: DateTime.utc(2026, 11, 4),
  );
}

Outfit _outfit({
  required int id,
  required int rating,
  required List<ClothesItem> clothes,
}) {
  return Outfit(
    outfitId: id,
    name: '코디 $id',
    rating: rating,
    createdAt: DateTime.utc(2026, 11, 4),
    items: clothes.map((c) => OutfitItem(clothes: c)).toList(),
  );
}

void main() {
  const engine = RecommendationEngine();

  group('RecommendationEngine - Score Formula & User Preference Aggregation', () {
    test('computes exact 0.4/0.4/0.2 weighted score without double weighting', () {
      final top = _cloth(
        id: 1,
        category: '상의',
        subCategory: '반팔',
        color: 'White',
        colorHex: '#F5F5F5',
        season: '여름',
      );
      final bottom = _cloth(
        id: 2,
        category: '하의',
        subCategory: '반바지',
        color: 'Navy',
        colorHex: '#141E46',
        season: '여름',
      );

      // No outfit history -> userScore = 50.0 (contribution 10.0)
      // At 29°C: both summer + summerLight -> weatherScore = 100.0 (contribution 40.0)
      // White + Navy -> neutral point colorScore = 92.0 (contribution 36.8)
      // Total = 40.0 + 36.8 + 10.0 = 86.8 -> rounded matchScore = 87
      final res = engine.recommendToday(
        closetItems: [top, bottom],
        temperature: 29.0,
      );

      expect(res.status, RecommendationStatus.ready);
      expect(res.outfits, hasLength(1));
      final rec = res.outfits.single;
      expect(rec.breakdown.weatherScore, closeTo(100.0, 1e-6));
      expect(rec.breakdown.colorScore, closeTo(92.0, 1e-6));
      expect(rec.breakdown.userScore, closeTo(50.0, 1e-6));
      expect(rec.breakdown.weatherContribution, closeTo(40.0, 1e-6));
      expect(rec.breakdown.colorContribution, closeTo(36.8, 1e-6));
      expect(rec.breakdown.userContribution, closeTo(10.0, 1e-6));
      expect(rec.rawTotalScore, closeTo(86.8, 1e-6));
      expect(rec.matchScore, 87);
    });

    test('rating changes shift ranking and deleted/invalid/duplicate outfit items are handled', () {
      final topA = _cloth(id: 1, category: '상의', colorHex: '#141E46', season: '가을');
      final topB = _cloth(id: 2, category: '상의', colorHex: '#141E46', season: '가을');
      final bottom = _cloth(id: 3, category: '하의', colorHex: '#E1CDAA', season: '가을');
      final deletedGhost = _cloth(id: 999, category: '상의', colorHex: '#141E46', season: '가을');

      // Initially tied on weather & color -> tie-break picks [1, 3] before [2, 3]
      final initial = engine.recommendToday(
        closetItems: [topB, topA, bottom],
        temperature: 18.0,
      );
      expect(initial.outfits.first.top!.clothesId, 1);

      // Give topB a 5-star outfit (100) and topA a 1-star outfit (0)
      // Also include duplicate topB in same outfit and deletedGhost and invalid rating=9
      final outfits = [
        _outfit(id: 10, rating: 1, clothes: [topA, bottom]),
        _outfit(id: 11, rating: 5, clothes: [topB, topB, bottom, deletedGhost]),
        _outfit(id: 12, rating: 9, clothes: [topA]), // invalid rating ignored
      ];

      final afterRatings = engine.recommendToday(
        closetItems: [topA, topB, bottom],
        outfits: outfits,
        temperature: 18.0,
      );
      expect(afterRatings.outfits.first.top!.clothesId, 2);
      expect(afterRatings.outfits.first.rawTotalScore,
          greaterThan(afterRatings.outfits.last.rawTotalScore));
    });
  });

  group('RecommendationEngine - Candidate Generation, Outer Selection & Determinism', () {
    test('returns insufficientCategories when closet is empty or missing top/bottom', () {
      final emptyRes = engine.recommendToday(closetItems: const [], temperature: 20.0);
      expect(emptyRes.status, RecommendationStatus.insufficientCategories);
      expect(emptyRes.missingCategories, ['상의', '하의']);
      expect(emptyRes.outfits, isEmpty);

      final onlyTop = engine.recommendToday(
        closetItems: [_cloth(id: 1, category: '상의')],
        temperature: 20.0,
      );
      expect(onlyTop.status, RecommendationStatus.insufficientCategories);
      expect(onlyTop.missingCategories, ['하의']);
    });

    test('evaluates all outers in cold weather instead of picking the first outer blindly', () {
      final top = _cloth(
        id: 1,
        category: '상의',
        colorHex: '#F5F5F5',
        season: '겨울',
      );
      final bottom = _cloth(
        id: 2,
        category: '하의',
        colorHex: '#141E46',
        season: '겨울',
      );
      final summerOuterFirst = _cloth(
        id: 3,
        category: '아우터',
        subCategory: '린넨 가디건',
        colorHex: '#C82828',
        season: '여름',
      );
      final winterOuterSecond = _cloth(
        id: 4,
        category: '아우터',
        subCategory: '울 코트',
        colorHex: '#1E1E1E',
        season: '겨울',
      );

      final res = engine.recommendToday(
        closetItems: [top, bottom, summerOuterFirst, winterOuterSecond],
        temperature: 3.0,
      );

      expect(res.outfits, isNotEmpty);
      expect(res.outfits.first.outer?.clothesId, 4);
    });

    test('is invariant to input order, deduplicates IDs, and never mutates input list', () {
      final items = [
        _cloth(id: 5, category: '아우터', colorHex: '#1E1E1E', season: '가을'),
        _cloth(id: 3, category: '하의', colorHex: '#E1CDAA', season: '가을'),
        _cloth(id: 1, category: '상의', colorHex: '#141E46', season: '가을'),
        _cloth(id: 4, category: '하의', colorHex: '#808080', season: '가을'),
        _cloth(id: 2, category: '상의', colorHex: '#F5F5F5', season: '가을'),
      ];
      final originalOrderIds = items.map((e) => e.clothesId).toList();
      final reversedWithDup = [...items.reversed, items.first];

      final res1 = engine.recommendToday(closetItems: items, temperature: 15.0);
      final res2 = engine.recommendToday(closetItems: reversedWithDup, temperature: 15.0);

      // Input list not mutated
      expect(items.map((e) => e.clothesId).toList(), equals(originalOrderIds));

      expect(res1.outfits.length, 3);
      expect(
        res1.outfits.map((o) => o.sortedClothesIds).toList(),
        equals(res2.outfits.map((o) => o.sortedClothesIds).toList()),
      );
    });

    test('supports weatherless recommendation with neutral weather=50 and warning', () {
      final top = _cloth(id: 1, category: '상의', colorHex: '#141E46', season: '여름');
      final bottom = _cloth(id: 2, category: '하의', colorHex: '#E1CDAA', season: '겨울');

      final res = engine.recommendToday(
        closetItems: [top, bottom],
        temperature: null,
      );

      expect(res.status, RecommendationStatus.ready);
      expect(res.temperatureSource, TemperatureSource.none);
      expect(res.outfits.single.breakdown.weatherScore, 50.0);
      expect(res.outfits.single.missingInfo, contains('기온 미반영'));
    });
  });

  group('RecommendationEngine - 1:1 Item Pairing', () {
    test('handles targetNotFound, unsupportedCategory, compatibility, and max 8 limit', () {
      final targetTop = _cloth(id: 1, category: '상의', colorHex: '#141E46');
      final shoes = _cloth(id: 2, category: '신발', colorHex: '#1E1E1E');
      final bottoms = List.generate(
        10,
        (i) => _cloth(
          id: 10 + i,
          category: '하의',
          colorHex: i.isEven ? '#E1CDAA' : '#808080',
        ),
      );
      final closet = [targetTop, shoes, ...bottoms];

      // Deleted / non-existent target
      final notFound = engine.recommendPairs(
        targetClothesId: 999,
        closetItems: closet,
        temperature: 20.0,
      );
      expect(notFound.status, PairingStatus.targetNotFound);
      expect(notFound.pairs, isEmpty);

      // Unsupported category (신발)
      final unsupported = engine.recommendPairs(
        targetClothesId: 2,
        closetItems: closet,
        temperature: 20.0,
      );
      expect(unsupported.status, PairingStatus.unsupportedCategory);
      expect(unsupported.pairs, isEmpty);

      // Compatible pairing for top -> returns at most 8 items, excluding self and shoes
      final pairsRes = engine.recommendPairs(
        targetClothesId: 1,
        closetItems: closet,
        temperature: 20.0,
      );
      expect(pairsRes.status, PairingStatus.ready);
      expect(pairsRes.pairs.length, 8);
      expect(pairsRes.pairs.every((p) => p.item.clothesId != 1), isTrue);
      expect(pairsRes.pairs.every((p) => p.item.category == '하의'), isTrue);
    });

    test('precomputed recommendToday matches individual service evaluations across all temperatures', () {
      final closet = [
        _cloth(id: 1, category: '상의', subCategory: '린넨 셔츠', colorHex: '#141E46', season: '여름'),
        _cloth(id: 2, category: '상의', subCategory: '니트', colorHex: '#E1CDAA', season: '가을, 겨울'),
        _cloth(id: 3, category: '상의', subCategory: '티셔츠', color: '알수없는색', colorHex: null, season: null),
        _cloth(id: 4, category: '하의', subCategory: '슬랙스', colorHex: '#1E1E1E', season: '사계절'),
        _cloth(id: 5, category: '하의', subCategory: '데님 팬츠', colorHex: '#2864C8', season: '봄, 가을'),
        _cloth(id: 6, category: '아우터', subCategory: '블레이저', colorHex: '#808080', season: '봄, 가을'),
        _cloth(id: 7, category: '아우터', subCategory: '패딩', colorHex: '#1E1E1E', season: '겨울'),
      ];
      final outfits = [
        _outfit(id: 1, rating: 5, clothes: [closet[0], closet[3]]),
        _outfit(id: 2, rating: 2, clothes: [closet[1], closet[4]]),
      ];
      final prefMap = engine.computeItemPreferenceScores(
        closetItems: closet,
        outfits: outfits,
      );

      for (final temp in <double?>[null, 3.0, 15.0, 18.0, 25.0, 30.0]) {
        final src = temp == null
            ? TemperatureSource.none
            : TemperatureSource.freshWeather;
        final res = engine.recommendToday(
          closetItems: closet,
          outfits: outfits,
          temperature: temp,
          temperatureSource: src,
          limit: 3,
        );
        expect(res.status, RecommendationStatus.ready);
        for (final rec in res.outfits) {
          final colorEval = colorHarmonyService.evaluateOutfit(rec.items);
          final tempEval = temperatureSuitabilityService.evaluateOutfit(
            rec.items,
            temperature: temp,
            source: src,
            enforceOuterPolicy: true,
          );
          final expectedUserScore = rec.items
                  .map((c) => prefMap[c.clothesId] ?? 50.0)
                  .reduce((a, b) => a + b) /
              rec.items.length;
          final expectedBreakdown = ScoreBreakdown(
            weatherScore: tempEval.score,
            colorScore: colorEval.score,
            userScore: expectedUserScore,
          );

          expect(rec.rawTotalScore, closeTo(expectedBreakdown.rawTotalScore, 1e-9));
          expect(rec.matchScore, expectedBreakdown.matchScore);
          expect(rec.breakdown.weatherScore, closeTo(tempEval.score, 1e-9));
          expect(rec.breakdown.colorScore, closeTo(colorEval.score, 1e-9));
          expect(rec.breakdown.userScore, closeTo(expectedUserScore, 1e-9));
          expect(rec.colorHarmony, colorEval.reason);
          expect(rec.temperatureAdvice, tempEval.advice);
        }
      }
    });
  });
}
