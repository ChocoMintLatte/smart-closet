import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/services/recommendation/temperature_suitability.dart';

ClothesItem _item({
  required int id,
  String category = '상의',
  String? subCategory,
  String? season = '사계절',
}) {
  return ClothesItem(
    clothesId: id,
    imagePath: 'clothes/$id.jpg',
    category: category,
    subCategory: subCategory,
    season: season,
    createdAt: DateTime.utc(2026, 11, 4),
  );
}

void main() {
  const service = TemperatureSuitabilityService();

  group('TemperatureSuitabilityService - 8 Bracket Boundaries & Inputs', () {
    test('classifies all 7 boundaries (just below, exact, just above) and negative temperatures', () {
      // 28.0 boundary
      expect(service.classifyBracket(27.99), TemperatureBracket.warm);
      expect(service.classifyBracket(28.0), TemperatureBracket.hot);
      expect(service.classifyBracket(28.01), TemperatureBracket.hot);

      // 23.0 boundary
      expect(service.classifyBracket(22.99), TemperatureBracket.mildWarm);
      expect(service.classifyBracket(23.0), TemperatureBracket.warm);
      expect(service.classifyBracket(23.01), TemperatureBracket.warm);

      // 20.0 boundary
      expect(service.classifyBracket(19.99), TemperatureBracket.mildCool);
      expect(service.classifyBracket(20.0), TemperatureBracket.mildWarm);
      expect(service.classifyBracket(20.01), TemperatureBracket.mildWarm);

      // 17.0 boundary
      expect(service.classifyBracket(16.99), TemperatureBracket.cool);
      expect(service.classifyBracket(17.0), TemperatureBracket.mildCool);
      expect(service.classifyBracket(17.01), TemperatureBracket.mildCool);

      // 12.0 boundary
      expect(service.classifyBracket(11.99), TemperatureBracket.chilly);
      expect(service.classifyBracket(12.0), TemperatureBracket.cool);
      expect(service.classifyBracket(12.01), TemperatureBracket.cool);

      // 9.0 boundary
      expect(service.classifyBracket(8.99), TemperatureBracket.cold);
      expect(service.classifyBracket(9.0), TemperatureBracket.chilly);
      expect(service.classifyBracket(9.01), TemperatureBracket.chilly);

      // 5.0 boundary
      expect(service.classifyBracket(4.99), TemperatureBracket.freezing);
      expect(service.classifyBracket(5.0), TemperatureBracket.cold);
      expect(service.classifyBracket(5.01), TemperatureBracket.cold);

      // Negative temperatures
      expect(service.classifyBracket(0.0), TemperatureBracket.freezing);
      expect(service.classifyBracket(-12.5), TemperatureBracket.freezing);
    });

    test('rejects NaN and Infinity with ArgumentError', () {
      expect(() => service.classifyBracket(double.nan), throwsArgumentError);
      expect(() => service.classifyBracket(double.infinity), throwsArgumentError);
      expect(() => service.classifyBracket(double.negativeInfinity), throwsArgumentError);
    });
  });

  group('TemperatureSuitabilityService - Season Normalization & Missing Outer Policy', () {
    test('handles composite seasons, unknown seasons, and subCategory adjustments', () {
      final springAutumn = _item(id: 1, season: '봄, 가을', subCategory: '맨투맨');
      final eval18 = service.evaluateItem(springAutumn, 18.0);
      expect(eval18.hasUnknownSeason, isFalse);
      // Base 96 + midLayer(+6) clamped to 100
      expect(eval18.score, 100.0);

      final unknownSeason = _item(id: 2, season: null);
      final evalUnk = service.evaluateItem(unknownSeason, 18.0);
      expect(evalUnk.hasUnknownSeason, isTrue);
      expect(evalUnk.score, 50.0);
    });

    test('applies missing-outer penalty and cap when temperature < 17°C', () {
      final winterTop = _item(id: 1, category: '상의', season: '겨울');
      final winterBottom = _item(id: 2, category: '하의', season: '겨울');
      final winterOuter = _item(id: 3, category: '아우터', season: '겨울', subCategory: '롱패딩');

      // At 2°C (freezing): without outer, capped at 40.0 and flagged as missingRecommendedOuter
      final withoutOuter = service.evaluateOutfit(
        [winterTop, winterBottom],
        temperature: 2.0,
      );
      expect(withoutOuter.missingRecommendedOuter, isTrue);
      expect(withoutOuter.score, lessThanOrEqualTo(40.0));
      expect(withoutOuter.missingInfo, contains('아우터 부족'));

      // With outer: high suitability score
      final withOuter = service.evaluateOutfit(
        [winterTop, winterBottom, winterOuter],
        temperature: 2.0,
      );
      expect(withOuter.missingRecommendedOuter, isFalse);
      expect(withOuter.score, 100.0);
    });

    test('returns neutral 50.0 when temperature is null or source is none', () {
      final top = _item(id: 1, category: '상의', season: '여름');
      final bottom = _item(id: 2, category: '하의', season: '겨울');

      final noTemp = service.evaluateOutfit([top, bottom], temperature: null);
      expect(noTemp.score, 50.0);
      expect(noTemp.missingInfo, contains('기온 미반영'));

      final explicitNoneSource = service.evaluateOutfit(
        [top, bottom],
        temperature: 20.0,
        source: TemperatureSource.none,
      );
      expect(explicitNoneSource.score, 50.0);
      expect(explicitNoneSource.missingInfo, contains('기온 미반영'));
    });
  });
}
