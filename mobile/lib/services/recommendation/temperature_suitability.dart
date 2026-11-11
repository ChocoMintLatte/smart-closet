import 'dart:math' as math;
import '../../models/clothes_item.dart';
import '../../models/recommendation_result.dart';

enum TemperatureBracket {
  hot('28℃ 이상 (한여름)', '통기성이 좋은 반팔·반바지 위주의 시원한 착장이 적합합니다.'),
  warm('23℃ ~ 27℃ (초여름/늦봄)', '가벼운 반팔이나 얇은 셔츠와 면바지 조합이 적합합니다.'),
  mildWarm('20℃ ~ 22℃ (선선한 봄/가을)', '긴팔 티셔츠·셔츠나 얇은 가디건 레이어링이 적합합니다.'),
  mildCool('17℃ ~ 19℃ (가을/봄)', '맨투맨·얇은 니트나 가벼운 자켓/가디건 조합이 적합합니다.'),
  cool('12℃ ~ 16℃ (환절기 쌀쌀함)', '자켓·가디건·야상 등 간절기 아우터 착용을 권장합니다.'),
  chilly('9℃ ~ 11℃ (초겨울/늦가을)', '트렌치코트·자켓과 도톰한 이너 조합을 권장합니다.'),
  cold('5℃ ~ 8℃ (겨울 시작)', '울 코트·가죽 자켓 등 보온성 있는 아우터 착용이 필요합니다.'),
  freezing('4℃ 이하 (한겨울 추위)', '패딩·두꺼운 코트 등 방한 중심의 한겨울 착장이 필요합니다.');

  final String label;
  final String defaultAdvice;
  const TemperatureBracket(this.label, this.defaultAdvice);
}

enum CanonicalSeason {
  spring('봄'),
  summer('여름'),
  autumn('가을'),
  winter('겨울'),
  allSeason('사계절');

  final String label;
  const CanonicalSeason(this.label);
}

class ItemTemperatureEvaluation {
  final double score; // [0, 100]
  final TemperatureBracket bracket;
  final Set<CanonicalSeason> matchedSeasons;
  final bool hasUnknownSeason;

  const ItemTemperatureEvaluation({
    required this.score,
    required this.bracket,
    required this.matchedSeasons,
    required this.hasUnknownSeason,
  });
}

class OutfitTemperatureEvaluation {
  final double score; // [0, 100]
  final TemperatureBracket? bracket;
  final String advice;
  final bool hasUnknownSeason;
  final bool missingRecommendedOuter;
  final List<String> missingInfo;

  const OutfitTemperatureEvaluation({
    required this.score,
    this.bracket,
    required this.advice,
    required this.hasUnknownSeason,
    required this.missingRecommendedOuter,
    required this.missingInfo,
  });
}

class TemperatureSuitabilityService {
  const TemperatureSuitabilityService();

  /// Base suitability table (0~100) per WEEK6_DESIGN.md section 7.3.
  static const Map<CanonicalSeason, Map<TemperatureBracket, double>> _baseScores = {
    CanonicalSeason.summer: {
      TemperatureBracket.hot: 100.0,
      TemperatureBracket.warm: 92.0,
      TemperatureBracket.mildWarm: 60.0,
      TemperatureBracket.mildCool: 35.0,
      TemperatureBracket.cool: 15.0,
      TemperatureBracket.chilly: 8.0,
      TemperatureBracket.cold: 5.0,
      TemperatureBracket.freezing: 0.0,
    },
    CanonicalSeason.spring: {
      TemperatureBracket.hot: 35.0,
      TemperatureBracket.warm: 72.0,
      TemperatureBracket.mildWarm: 96.0,
      TemperatureBracket.mildCool: 96.0,
      TemperatureBracket.cool: 82.0,
      TemperatureBracket.chilly: 55.0,
      TemperatureBracket.cold: 30.0,
      TemperatureBracket.freezing: 15.0,
    },
    CanonicalSeason.autumn: {
      TemperatureBracket.hot: 25.0,
      TemperatureBracket.warm: 62.0,
      TemperatureBracket.mildWarm: 92.0,
      TemperatureBracket.mildCool: 96.0,
      TemperatureBracket.cool: 90.0,
      TemperatureBracket.chilly: 72.0,
      TemperatureBracket.cold: 45.0,
      TemperatureBracket.freezing: 25.0,
    },
    CanonicalSeason.winter: {
      TemperatureBracket.hot: 0.0,
      TemperatureBracket.warm: 5.0,
      TemperatureBracket.mildWarm: 18.0,
      TemperatureBracket.mildCool: 35.0,
      TemperatureBracket.cool: 62.0,
      TemperatureBracket.chilly: 85.0,
      TemperatureBracket.cold: 96.0,
      TemperatureBracket.freezing: 100.0,
    },
    CanonicalSeason.allSeason: {
      TemperatureBracket.hot: 70.0,
      TemperatureBracket.warm: 78.0,
      TemperatureBracket.mildWarm: 84.0,
      TemperatureBracket.mildCool: 84.0,
      TemperatureBracket.cool: 80.0,
      TemperatureBracket.chilly: 72.0,
      TemperatureBracket.cold: 64.0,
      TemperatureBracket.freezing: 55.0,
    },
  };

  static const List<String> _summerLightKeywords = [
    '반팔',
    '민소매',
    '반바지',
    '린넨',
    '숏팬츠',
  ];

  static const List<String> _midLayerKeywords = [
    '맨투맨',
    '후드',
    '가디건',
    '자켓',
    '트렌치',
    '야상',
    '바람막이',
  ];

  static const List<String> _heavyWinterKeywords = [
    '롱패딩',
    '숏패딩',
    '패딩',
    '두꺼운 코트',
    '울 코트',
    '기모',
    '히트텍',
  ];

  static void validateFiniteTemperature(double temperature) {
    if (!temperature.isFinite) {
      throw ArgumentError.value(
        temperature,
        'temperature',
        '기온은 유한한 실수(finite number)여야 합니다.',
      );
    }
  }

  /// Classifies a finite real temperature into one of the 8 continuous half-open brackets.
  TemperatureBracket classifyBracket(double temperature) {
    validateFiniteTemperature(temperature);
    if (temperature >= 28.0) return TemperatureBracket.hot;
    if (temperature >= 23.0) return TemperatureBracket.warm;
    if (temperature >= 20.0) return TemperatureBracket.mildWarm;
    if (temperature >= 17.0) return TemperatureBracket.mildCool;
    if (temperature >= 12.0) return TemperatureBracket.cool;
    if (temperature >= 9.0) return TemperatureBracket.chilly;
    if (temperature >= 5.0) return TemperatureBracket.cold;
    return TemperatureBracket.freezing;
  }

  /// Parses known season tokens from raw season string (e.g. '봄, 가을', '겨울').
  static Set<CanonicalSeason> parseSeasons(String? rawSeason) {
    if (rawSeason == null) return const {};
    final normalized = rawSeason.trim().toLowerCase();
    if (normalized.isEmpty) return const {};

    final result = <CanonicalSeason>{};
    final tokens = normalized
        .split(RegExp(r'[,/|·\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);

    for (final token in tokens) {
      if (token == '봄' || token == 'spring') {
        result.add(CanonicalSeason.spring);
      } else if (token == '여름' || token == 'summer') {
        result.add(CanonicalSeason.summer);
      } else if (token == '가을' || token == 'autumn' || token == 'fall') {
        result.add(CanonicalSeason.autumn);
      } else if (token == '겨울' || token == 'winter') {
        result.add(CanonicalSeason.winter);
      } else if (token == '사계절' ||
          token == '4계절' ||
          token == 'all' ||
          token == 'all-season') {
        result.add(CanonicalSeason.allSeason);
      }
    }

    return result;
  }

  static double _subCategoryAdjustment(
    String? subCategory,
    TemperatureBracket bracket,
  ) {
    if (subCategory == null || subCategory.trim().isEmpty) return 0.0;
    final sub = subCategory.trim().toLowerCase();

    final isSummerLight = _summerLightKeywords.any((k) => sub.contains(k));
    final isHeavyWinter = _heavyWinterKeywords.any((k) => sub.contains(k));
    final isMidLayer = !isHeavyWinter && _midLayerKeywords.any((k) => sub.contains(k));

    double delta = 0.0;
    if (isSummerLight) {
      if (bracket == TemperatureBracket.hot ||
          bracket == TemperatureBracket.warm) {
        delta += 8.0;
      } else if (bracket == TemperatureBracket.cool ||
          bracket == TemperatureBracket.chilly ||
          bracket == TemperatureBracket.cold ||
          bracket == TemperatureBracket.freezing) {
        delta -= 20.0;
      }
    }
    if (isMidLayer) {
      if (bracket == TemperatureBracket.mildWarm ||
          bracket == TemperatureBracket.mildCool ||
          bracket == TemperatureBracket.cool ||
          bracket == TemperatureBracket.chilly) {
        delta += 6.0;
      } else if (bracket == TemperatureBracket.hot) {
        delta -= 15.0;
      }
    }
    if (isHeavyWinter) {
      if (bracket == TemperatureBracket.cold ||
          bracket == TemperatureBracket.freezing) {
        delta += 8.0;
      } else if (bracket == TemperatureBracket.hot ||
          bracket == TemperatureBracket.warm ||
          bracket == TemperatureBracket.mildWarm) {
        delta -= 25.0;
      }
    }
    return delta;
  }

  /// Evaluates a single clothing item's suitability for [temperature] on a [0, 100] scale.
  ItemTemperatureEvaluation evaluateItem(
    ClothesItem item,
    double temperature,
  ) {
    final bracket = classifyBracket(temperature);
    final seasons = parseSeasons(item.season);

    if (seasons.isEmpty) {
      final adjusted = (50.0 + _subCategoryAdjustment(item.subCategory, bracket))
          .clamp(0.0, 100.0);
      return ItemTemperatureEvaluation(
        score: adjusted,
        bracket: bracket,
        matchedSeasons: const {},
        hasUnknownSeason: true,
      );
    }

    double baseScore = 0.0;
    for (final s in seasons) {
      final tableScore = _baseScores[s]![bracket]!;
      if (tableScore > baseScore) {
        baseScore = tableScore;
      }
    }

    final adjusted = (baseScore + _subCategoryAdjustment(item.subCategory, bracket))
        .clamp(0.0, 100.0);

    return ItemTemperatureEvaluation(
      score: adjusted,
      bracket: bracket,
      matchedSeasons: seasons,
      hasUnknownSeason: false,
    );
  }

  /// Evaluates an outfit (or pair) for [temperature].
  /// If [temperature] is null or [source] is [TemperatureSource.none], returns neutral 50.0.
  OutfitTemperatureEvaluation evaluateOutfit(
    List<ClothesItem> items, {
    double? temperature,
    TemperatureSource source = TemperatureSource.freshWeather,
    bool enforceOuterPolicy = true,
  }) {
    if (temperature == null || source == TemperatureSource.none) {
      final hasUnknownSeason =
          items.any((item) => parseSeasons(item.season).isEmpty);
      final missing = <String>['기온 미반영'];
      if (hasUnknownSeason) {
        missing.add('계절 정보 부족');
      }
      return OutfitTemperatureEvaluation(
        score: 50.0,
        bracket: null,
        advice: '기온 미반영 (색상 조화 및 선호도 기준으로 추천합니다)',
        hasUnknownSeason: hasUnknownSeason,
        missingRecommendedOuter: false,
        missingInfo: missing,
      );
    }

    validateFiniteTemperature(temperature);
    final bracket = classifyBracket(temperature);

    if (items.isEmpty) {
      return OutfitTemperatureEvaluation(
        score: 50.0,
        bracket: bracket,
        advice: bracket.defaultAdvice,
        hasUnknownSeason: false,
        missingRecommendedOuter: false,
        missingInfo: const [],
      );
    }

    double sum = 0.0;
    bool hasUnknownSeason = false;
    for (final item in items) {
      final eval = evaluateItem(item, temperature);
      sum += eval.score;
      if (eval.hasUnknownSeason) {
        hasUnknownSeason = true;
      }
    }

    double score = sum / items.length;
    final hasOuter = items.any((item) => item.category.trim() == '아우터');
    bool missingOuter = false;

    // Hot weather outer penalty (applies to both full outfits and pairings)
    if (hasOuter &&
        (bracket == TemperatureBracket.hot ||
            bracket == TemperatureBracket.warm)) {
      score = (score - 25.0).clamp(0.0, 100.0);
    }

    // Missing outer penalty & cap when enforceOuterPolicy is enabled and t < 17°C
    if (enforceOuterPolicy && !hasOuter && temperature < 17.0) {
      missingOuter = true;
      switch (bracket) {
        case TemperatureBracket.cool:
          score = math.min(75.0, score - 15.0);
          break;
        case TemperatureBracket.chilly:
          score = math.min(65.0, score - 25.0);
          break;
        case TemperatureBracket.cold:
          score = math.min(50.0, score - 35.0);
          break;
        case TemperatureBracket.freezing:
          score = math.min(40.0, score - 45.0);
          break;
        default:
          break;
      }
      score = score.clamp(0.0, 100.0);
    }

    final missingInfo = <String>[];
    if (missingOuter) {
      missingInfo.add('아우터 부족');
    }
    if (hasUnknownSeason) {
      missingInfo.add('계절 정보 부족');
    }

    String advice = '${bracket.label} • ${bracket.defaultAdvice}';
    if (missingOuter) {
      advice = '${bracket.label} • 아우터가 없어 상·하의만으로 구성된 추천입니다.';
    } else if (hasUnknownSeason) {
      advice = '$advice (일부 의류 계절 정보 미입력)';
    }

    return OutfitTemperatureEvaluation(
      score: score.clamp(0.0, 100.0),
      bracket: bracket,
      advice: advice,
      hasUnknownSeason: hasUnknownSeason,
      missingRecommendedOuter: missingOuter,
      missingInfo: missingInfo,
    );
  }
}

const temperatureSuitabilityService = TemperatureSuitabilityService();
