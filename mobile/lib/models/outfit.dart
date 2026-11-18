import 'clothes_item.dart';
import 'weather_data.dart';

class OutfitItemInput {
  final int clothesId;
  final String layerRole;
  final int zIndex;
  final double? posX;
  final double? posY;
  final double scale;
  final double rotation;

  const OutfitItemInput({
    required this.clothesId,
    this.layerRole = 'top',
    this.zIndex = 0,
    this.posX,
    this.posY,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  bool get hasCanvasTransform => posX != null && posY != null;

  // shortcut: packs canvas transform into layer_role TEXT (role|x,y,scale,rot) to keep SQLite v2 4-column outfit_clothes schema, split into dedicated columns if SQL ever queries by coordinates
  static ({
    String role,
    double? posX,
    double? posY,
    double scale,
    double rotation,
  }) parseLayerRoleSpec(String? raw, {String fallbackRole = 'top'}) {
    if (raw == null || raw.trim().isEmpty) {
      return (
        role: fallbackRole,
        posX: null,
        posY: null,
        scale: 1.0,
        rotation: 0.0,
      );
    }
    final trimmed = raw.trim();
    final pipeIdx = trimmed.indexOf('|');
    if (pipeIdx < 0) {
      return (
        role: trimmed,
        posX: null,
        posY: null,
        scale: 1.0,
        rotation: 0.0,
      );
    }
    final rolePart = trimmed.substring(0, pipeIdx).trim();
    final role = rolePart.isNotEmpty ? rolePart : fallbackRole;
    final payload = trimmed.substring(pipeIdx + 1).trim();
    final parts = payload.split(',');
    if (parts.length == 4) {
      final x = double.tryParse(parts[0].trim());
      final y = double.tryParse(parts[1].trim());
      final s = double.tryParse(parts[2].trim());
      final r = double.tryParse(parts[3].trim());
      if (x != null &&
          x.isFinite &&
          y != null &&
          y.isFinite &&
          s != null &&
          s.isFinite &&
          r != null &&
          r.isFinite) {
        return (
          role: role,
          posX: x.clamp(0.0, 1.0).toDouble(),
          posY: y.clamp(0.0, 1.0).toDouble(),
          scale: s.clamp(0.5, 2.0).toDouble(),
          rotation: r.clamp(-3.1416, 3.1416).toDouble(),
        );
      }
    }
    return (
      role: role,
      posX: null,
      posY: null,
      scale: 1.0,
      rotation: 0.0,
    );
  }

  static String encodeLayerRoleSpec({
    required String role,
    double? posX,
    double? posY,
    double scale = 1.0,
    double rotation = 0.0,
  }) {
    final cleanRole =
        role.split('|').first.trim().isNotEmpty ? role.split('|').first.trim() : 'top';
    final hasNonDefaultTransform = posX != null ||
        posY != null ||
        (scale - 1.0).abs() >= 1e-4 ||
        rotation.abs() >= 1e-4;
    if (!hasNonDefaultTransform) {
      return cleanRole;
    }
    final clampedX = (posX ?? 0.5).clamp(0.0, 1.0).toDouble();
    final clampedY = (posY ?? 0.5).clamp(0.0, 1.0).toDouble();
    final clampedScale = scale.clamp(0.5, 2.0).toDouble();
    final clampedRot = rotation.clamp(-3.1416, 3.1416).toDouble();
    return '$cleanRole|${clampedX.toStringAsFixed(4)},${clampedY.toStringAsFixed(4)},${clampedScale.toStringAsFixed(4)},${clampedRot.toStringAsFixed(4)}';
  }

  static ({String role, double x, double y, int baseZ})
      defaultPlacementForCategory(String category, {int index = 0}) {
    switch (category) {
      case '아우터':
        return (role: 'outer', x: 0.56, y: 0.30, baseZ: 30);
      case '상의':
      case '원피스':
        return (role: 'top', x: 0.44, y: 0.28, baseZ: 20);
      case '하의':
        return (role: 'bottom', x: 0.50, y: 0.62, baseZ: 10);
      case '신발':
        return (role: 'shoes', x: 0.50, y: 0.85, baseZ: 0);
      default:
        final x = (0.76 - (index % 3) * 0.12).clamp(0.15, 0.85).toDouble();
        final y = (0.24 + (index % 3) * 0.18).clamp(0.15, 0.85).toDouble();
        return (role: 'acc', x: x, y: y, baseZ: 40 + index);
    }
  }

  factory OutfitItemInput.fromMap(Map<String, dynamic> map) {
    final rawId = map['clothes_id'];
    if (rawId is! int) {
      throw const FormatException('clothes_id must be an integer');
    }
    final parsed = parseLayerRoleSpec(map['layer_role'] as String?);
    final rawX = (map['pos_x'] as num?)?.toDouble() ?? parsed.posX;
    final rawY = (map['pos_y'] as num?)?.toDouble() ?? parsed.posY;
    final rawScale = (map['scale'] as num?)?.toDouble() ?? parsed.scale;
    final rawRot = (map['rotation'] as num?)?.toDouble() ?? parsed.rotation;
    return OutfitItemInput(
      clothesId: rawId,
      layerRole: parsed.role,
      zIndex: (map['z_index'] as num?)?.toInt() ?? 0,
      posX: rawX?.clamp(0.0, 1.0).toDouble(),
      posY: rawY?.clamp(0.0, 1.0).toDouble(),
      scale: rawScale.clamp(0.5, 2.0).toDouble(),
      rotation: rawRot.clamp(-3.1416, 3.1416).toDouble(),
    );
  }

  Map<String, dynamic> toMap({required int outfitId}) {
    return {
      'outfit_id': outfitId,
      'clothes_id': clothesId,
      'layer_role': encodeLayerRoleSpec(
        role: layerRole,
        posX: posX,
        posY: posY,
        scale: scale,
        rotation: rotation,
      ),
      'z_index': zIndex,
    };
  }
}

class OutfitItem {
  final ClothesItem clothes;
  final String layerRole;
  final int zIndex;
  final double? posX;
  final double? posY;
  final double scale;
  final double rotation;

  bool get hasCanvasTransform => posX != null && posY != null;

  const OutfitItem._({
    required this.clothes,
    required this.layerRole,
    required this.zIndex,
    this.posX,
    this.posY,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  factory OutfitItem({
    required ClothesItem clothes,
    String? layerRole,
    int zIndex = 0,
    double? posX,
    double? posY,
    double scale = 1.0,
    double rotation = 0.0,
  }) {
    final fallback = _defaultLayerRoleForCategory(clothes.category);
    final parsed = OutfitItemInput.parseLayerRoleSpec(
      layerRole,
      fallbackRole: fallback,
    );
    final resolvedX = (posX ?? parsed.posX)?.clamp(0.0, 1.0).toDouble();
    final resolvedY = (posY ?? parsed.posY)?.clamp(0.0, 1.0).toDouble();
    final useParsedTransform =
        posX == null && posY == null && parsed.posX != null;
    final resolvedScale = (useParsedTransform && (scale - 1.0).abs() < 1e-4)
        ? parsed.scale
        : scale.clamp(0.5, 2.0).toDouble();
    final resolvedRotation = (useParsedTransform && rotation.abs() < 1e-4)
        ? parsed.rotation
        : rotation.clamp(-3.1416, 3.1416).toDouble();

    return OutfitItem._(
      clothes: clothes,
      layerRole: parsed.role,
      zIndex: zIndex,
      posX: resolvedX,
      posY: resolvedY,
      scale: resolvedScale,
      rotation: resolvedRotation,
    );
  }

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
      posX: posX,
      posY: posY,
      scale: scale,
      rotation: rotation,
    );
  }

  factory OutfitItem.fromJson(Map<String, dynamic> json) {
    return OutfitItem(
      clothes: ClothesItem.fromJson(json['clothes'] as Map<String, dynamic>),
      layerRole: json['layer_role'] as String?,
      zIndex: (json['z_index'] as num?)?.toInt() ?? 0,
      posX: (json['pos_x'] as num?)?.toDouble(),
      posY: (json['pos_y'] as num?)?.toDouble(),
      scale: (json['scale'] as num?)?.toDouble() ?? 1.0,
      rotation: (json['rotation'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'clothes': clothes.toJson(),
      'layer_role': layerRole,
      'z_index': zIndex,
      if (posX != null) 'pos_x': posX,
      if (posY != null) 'pos_y': posY,
      if ((scale - 1.0).abs() >= 1e-4) 'scale': scale,
      if (rotation.abs() >= 1e-4) 'rotation': rotation,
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
