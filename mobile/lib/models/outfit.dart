import 'clothes_item.dart';
import 'weather_data.dart';

class OutfitItem {
  final ClothesItem clothes;
  final String? layerRole;
  final int zIndex;

  OutfitItem({
    required this.clothes,
    this.layerRole,
    this.zIndex = 0,
  });

  factory OutfitItem.fromJson(Map<String, dynamic> json) {
    return OutfitItem(
      clothes: ClothesItem.fromJson(json['clothes']),
      layerRole: json['layer_role'],
      zIndex: json['z_index'] ?? 0,
    );
  }
}

class Outfit {
  final int outfitId;
  final int userId;
  final String name;
  final String? description;
  final int rating;
  final DateTime createdAt;
  final List<OutfitItem> items;
  final OutfitWeatherInfo? weather;

  Outfit({
    required this.outfitId,
    required this.userId,
    required this.name,
    this.description,
    required this.rating,
    required this.createdAt,
    required this.items,
    this.weather,
  });

  factory Outfit.fromJson(Map<String, dynamic> json) {
    var itemsJson = json['items'] as List<dynamic>? ?? [];
    List<OutfitItem> itemsList =
        itemsJson.map((i) => OutfitItem.fromJson(i)).toList();

    return Outfit(
      outfitId: json['outfit_id'] ?? 0,
      userId: json['user_id'] ?? 0,
      name: json['name'] ?? '새 코디',
      description: json['description'],
      rating: json['rating'] ?? 5,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'])
          : DateTime.now(),
      items: itemsList,
      weather: json['weather'] != null
          ? OutfitWeatherInfo.fromJson(json['weather'])
          : null,
    );
  }
}
