import 'clothes_item.dart';

enum TemperatureSource {
  freshWeather,
  staleWeather,
  manualInput,
  none;

  String get badgeLabel {
    switch (this) {
      case TemperatureSource.freshWeather:
        return '현재 날씨 기준';
      case TemperatureSource.staleWeather:
        return '마지막 날씨 기준';
      case TemperatureSource.manualInput:
        return '입력 기온 기준';
      case TemperatureSource.none:
        return '기온 미반영';
    }
  }
}

enum RecommendationStatus {
  ready,
  insufficientCategories,
}

enum PairingStatus {
  ready,
  targetNotFound,
  unsupportedCategory,
  noCandidates,
}

class ScoreBreakdown {
  /// Normalized weather suitability score in [0, 100].
  final double weatherScore;

  /// Normalized color harmony score in [0, 100].
  final double colorScore;

  /// Normalized user preference score in [0, 100].
  final double userScore;

  const ScoreBreakdown({
    required this.weatherScore,
    required this.colorScore,
    required this.userScore,
  });

  /// Weighted weather contribution in [0, 40].
  double get weatherContribution => 0.4 * weatherScore;

  /// Weighted color contribution in [0, 40].
  double get colorContribution => 0.4 * colorScore;

  /// Weighted user preference contribution in [0, 20].
  double get userContribution => 0.2 * userScore;

  /// Unrounded composite score in [0, 100]. Used for deterministic sorting.
  double get rawTotalScore =>
      (weatherContribution + colorContribution + userContribution)
          .clamp(0.0, 100.0);

  /// Rounded display score in [0, 100].
  int get matchScore => rawTotalScore.round().clamp(0, 100);
}

class RecommendedOutfit {
  final String title;
  final int matchScore;
  final double rawTotalScore;
  final ScoreBreakdown breakdown;
  final String colorHarmony;
  final String temperatureAdvice;
  final List<String> reasons;
  final List<String> missingInfo;
  final TemperatureSource temperatureSource;
  final ClothesItem? top;
  final ClothesItem? bottom;
  final ClothesItem? outer;
  final ClothesItem? shoes;
  final List<int> sortedClothesIds;

  RecommendedOutfit({
    required this.title,
    int? matchScore,
    double? rawTotalScore,
    ScoreBreakdown? breakdown,
    required this.colorHarmony,
    required this.temperatureAdvice,
    this.reasons = const [],
    this.missingInfo = const [],
    this.temperatureSource = TemperatureSource.freshWeather,
    this.top,
    this.bottom,
    this.outer,
    this.shoes,
    List<int>? sortedClothesIds,
  })  : breakdown = breakdown ??
            const ScoreBreakdown(
              weatherScore: 50.0,
              colorScore: 50.0,
              userScore: 50.0,
            ),
        rawTotalScore = rawTotalScore ??
            (breakdown?.rawTotalScore ?? (matchScore?.toDouble() ?? 50.0)),
        matchScore = matchScore ??
            (breakdown?.matchScore ??
                (rawTotalScore?.round().clamp(0, 100) ?? 50)),
        sortedClothesIds = sortedClothesIds ??
            _computeSortedIds([top, bottom, outer, shoes]);

  static List<int> _computeSortedIds(List<ClothesItem?> items) {
    final ids = items
        .whereType<ClothesItem>()
        .map((e) => e.clothesId)
        .toSet()
        .toList()
      ..sort();
    return List.unmodifiable(ids);
  }

  List<ClothesItem> get items => [
        if (outer != null) outer!,
        if (top != null) top!,
        if (bottom != null) bottom!,
        if (shoes != null) shoes!,
      ];

  factory RecommendedOutfit.fromJson(Map<String, dynamic> json) {
    final score = (json['match_score'] as num?)?.toInt() ?? 50;
    return RecommendedOutfit(
      title: json['title'] ?? '',
      matchScore: score,
      rawTotalScore: score.toDouble(),
      colorHarmony: json['color_harmony'] ?? '',
      temperatureAdvice: json['temperature_advice'] ?? '',
      top: json['top'] != null ? ClothesItem.fromJson(json['top']) : null,
      bottom:
          json['bottom'] != null ? ClothesItem.fromJson(json['bottom']) : null,
      outer: json['outer'] != null ? ClothesItem.fromJson(json['outer']) : null,
      shoes: json['shoes'] != null ? ClothesItem.fromJson(json['shoes']) : null,
    );
  }
}

class TodayRecommendationResult {
  final RecommendationStatus status;
  final List<RecommendedOutfit> outfits;
  final List<String> missingCategories;
  final List<String> warnings;
  final String message;
  final TemperatureSource temperatureSource;
  final double? referenceTemperature;
  final int candidateCount;

  const TodayRecommendationResult({
    required this.status,
    required this.outfits,
    this.missingCategories = const [],
    this.warnings = const [],
    required this.message,
    this.temperatureSource = TemperatureSource.freshWeather,
    this.referenceTemperature,
    this.candidateCount = 0,
  });

  bool get hasRecommendations => outfits.isNotEmpty;
}

class RecommendedPairItem {
  final ClothesItem item;
  final String harmonyType;
  final int score;
  final double rawTotalScore;
  final ScoreBreakdown breakdown;
  final String reason;
  final List<String> missingInfo;

  RecommendedPairItem({
    required this.item,
    required this.harmonyType,
    int? score,
    double? rawTotalScore,
    ScoreBreakdown? breakdown,
    required this.reason,
    this.missingInfo = const [],
  })  : breakdown = breakdown ??
            const ScoreBreakdown(
              weatherScore: 50.0,
              colorScore: 50.0,
              userScore: 50.0,
            ),
        rawTotalScore = rawTotalScore ??
            (breakdown?.rawTotalScore ?? (score?.toDouble() ?? 50.0)),
        score = score ??
            (breakdown?.matchScore ??
                (rawTotalScore?.round().clamp(0, 100) ?? 50));

  factory RecommendedPairItem.fromJson(Map<String, dynamic> json) {
    final parsedScore = (json['score'] as num?)?.toInt() ?? 50;
    return RecommendedPairItem(
      item: ClothesItem.fromJson(json['item']),
      harmonyType: json['harmony_type'] ?? '',
      score: parsedScore,
      rawTotalScore: parsedScore.toDouble(),
      reason: json['reason'] ?? '',
    );
  }
}

class PairRecommendationResult {
  final PairingStatus status;
  final ClothesItem? targetItem;
  final List<RecommendedPairItem> pairs;
  final String message;
  final TemperatureSource temperatureSource;
  final double? referenceTemperature;

  const PairRecommendationResult({
    required this.status,
    this.targetItem,
    this.pairs = const [],
    required this.message,
    this.temperatureSource = TemperatureSource.freshWeather,
    this.referenceTemperature,
  });
}
