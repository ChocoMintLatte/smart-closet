import 'clothes_item.dart';
import 'weather_data.dart';

class OutfitItemInput {
  final int clothesId;
  final String layerRole;
  final int zIndex;

  const OutfitItemInput({
    required this.clothesId,
    this.layerRole = 'top',
    this.zIndex = 0,
  });

  factory OutfitItemInput.fromMap(Map<String, dynamic> map) {
    final rawId = map['clothes_id'];
    if (rawId is! int) {
      throw const FormatException('clothes_id must be an integer');
    }
    final role = (map['layer_role'] as String?)?.trim();
    return OutfitItemInput(
      clothesId: rawId,
      layerRole: (role != null && role.isNotEmpty) ? role : 'top',
      zIndex: (map['z_index'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap({required int outfitId}) {
    return {
      'outfit_id': outfitId,
      'clothes_id': clothesId,
      'layer_role': layerRole.trim().isNotEmpty ? layerRole.trim() : 'top',
      'z_index': zIndex,
    };
  }
}

class OutfitItem {
  final ClothesItem clothes;
  final String layerRole;
  final int zIndex;

  OutfitItem({
    required this.clothes,
    String? layerRole,
    this.zIndex = 0,
  }) : layerRole = (layerRole != null && layerRole.trim().isNotEmpty)
            ? layerRole.trim()
            : _defaultLayerRoleForCategory(clothes.category);

  static String _defaultLayerRoleForCategory(String category) {
    switch (category) {
      case '아우터':
        return 'outer';
      case '상의':
      case '원피스':
        return 'top';
      case '하의':
        return 'bottom';
      case '신발':
        return 'shoes';
      case '액세서리':
      case '악세서리':
        return 'acc';
      default:
        return 'top';
    }
  }

  OutfitItemInput toInput() {
    return OutfitItemInput(
      clothesId: clothes.clothesId,
      layerRole: layerRole,
      zIndex: zIndex,
    );
  }

  factory OutfitItem.fromJson(Map<String, dynamic> json) {
    return OutfitItem(
      clothes: ClothesItem.fromJson(json['clothes'] as Map<String, dynamic>),
      layerRole: json['layer_role'] as String?,
      zIndex: (json['z_index'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'clothes': clothes.toJson(),
      'layer_role': layerRole,
      'z_index': zIndex,
    };
  }
}

class Outfit {
  final int outfitId;
  final int? userId;
  final String name;
  final String? description;
  final int rating;
  final DateTime createdAt;
  final List<OutfitItem> items;
  final OutfitWeatherInfo? weather;

  Outfit({
    required this.outfitId,
    this.userId,
    required this.name,
    this.description,
    this.rating = 5,
    required this.createdAt,
    required this.items,
    this.weather,
  });

  /// True when all clothing items originally mapped to this outfit were deleted from the closet.
  bool get hasNoRemainingClothes => items.isEmpty;

  Outfit copyWith({
    int? outfitId,
    int? userId,
    String? name,
    String? description,
    int? rating,
    DateTime? createdAt,
    List<OutfitItem>? items,
    OutfitWeatherInfo? weather,
  }) {
    return Outfit(
      outfitId: outfitId ?? this.outfitId,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      description: description ?? this.description,
      rating: rating ?? this.rating,
      createdAt: createdAt ?? this.createdAt,
      items: items ?? this.items,
      weather: weather ?? this.weather,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'name': name.trim(),
      'description': description,
      'rating': rating,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
    if (outfitId > 0) {
      map['outfit_id'] = outfitId;
    }
    return map;
  }

  factory Outfit.fromMap(
    Map<String, dynamic> map, {
    List<OutfitItem> items = const [],
    OutfitWeatherInfo? weather,
  }) {
    return Outfit(
      outfitId: (map['outfit_id'] as num?)?.toInt() ?? 0,
      name: (map['name'] as String?) ?? '새 코디',
      description: map['description'] as String?,
      rating: (map['rating'] as num?)?.toInt() ?? 5,
      createdAt: map['created_at'] is String
          ? (DateTime.tryParse(map['created_at'] as String)?.toUtc() ??
              DateTime.now().toUtc())
          : DateTime.now().toUtc(),
      items: items,
      weather: weather,
    );
  }

  factory Outfit.fromJson(Map<String, dynamic> json) {
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    final itemsList = itemsJson
        .map((i) => OutfitItem.fromJson(i as Map<String, dynamic>))
        .toList();

    return Outfit(
      outfitId: (json['outfit_id'] as num?)?.toInt() ?? 0,
      userId: (json['user_id'] as num?)?.toInt(),
      name: (json['name'] as String?) ?? '새 코디',
      description: json['description'] as String?,
      rating: (json['rating'] as num?)?.toInt() ?? 5,
      createdAt: json['created_at'] is String
          ? (DateTime.tryParse(json['created_at'] as String)?.toUtc() ??
              DateTime.now().toUtc())
          : DateTime.now().toUtc(),
      items: itemsList,
      weather: json['weather'] != null
          ? OutfitWeatherInfo.fromJson(json['weather'] as Map<String, dynamic>)
          : null,
    );
  }
}
