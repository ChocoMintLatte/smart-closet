import 'clothes_item.dart';

class RecommendedOutfit {
  final String title;
  final int matchScore;
  final String colorHarmony;
  final String temperatureAdvice;
  final ClothesItem? top;
  final ClothesItem? bottom;
  final ClothesItem? outer;
  final ClothesItem? shoes;

  RecommendedOutfit({
    required this.title,
    required this.matchScore,
    required this.colorHarmony,
    required this.temperatureAdvice,
    this.top,
    this.bottom,
    this.outer,
    this.shoes,
  });

  factory RecommendedOutfit.fromJson(Map<String, dynamic> json) {
    return RecommendedOutfit(
      title: json['title'] ?? '',
      matchScore: json['match_score'] ?? 80,
      colorHarmony: json['color_harmony'] ?? '',
      temperatureAdvice: json['temperature_advice'] ?? '',
      top: json['top'] != null ? ClothesItem.fromJson(json['top']) : null,
      bottom: json['bottom'] != null ? ClothesItem.fromJson(json['bottom']) : null,
      outer: json['outer'] != null ? ClothesItem.fromJson(json['outer']) : null,
      shoes: json['shoes'] != null ? ClothesItem.fromJson(json['shoes']) : null,
    );
  }
}

class RecommendedPairItem {
  final ClothesItem item;
  final String harmonyType;
  final int score;
  final String reason;

  RecommendedPairItem({
    required this.item,
    required this.harmonyType,
    required this.score,
    required this.reason,
  });

  factory RecommendedPairItem.fromJson(Map<String, dynamic> json) {
    return RecommendedPairItem(
      item: ClothesItem.fromJson(json['item']),
      harmonyType: json['harmony_type'] ?? '',
      score: json['score'] ?? 80,
      reason: json['reason'] ?? '',
    );
  }
}
