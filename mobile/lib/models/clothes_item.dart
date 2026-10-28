class ClothesItem {
  final int clothesId;
  final int? userId;
  final String imagePath;
  final String? cleanImagePath;
  final String category;
  final String? subCategory;
  final String? color;
  final String? colorHex;
  final String? season;
  final String? material;
  final String? pattern;
  final String? styleTags;
  final DateTime createdAt;

  ClothesItem({
    required this.clothesId,
    this.userId = 0,
    required this.imagePath,
    this.cleanImagePath,
    required this.category,
    this.subCategory,
    this.color,
    this.colorHex,
    this.season,
    this.material,
    this.pattern,
    this.styleTags,
    required this.createdAt,
  });

  // Backward compatibility getters
  String get imageUrl => imagePath;
  String? get cleanImageUrl => cleanImagePath;
  String get displayImageUrl => cleanImagePath ?? imagePath;

  // SQLite Map Serialization (ERD v2.0 compliant)
  factory ClothesItem.fromMap(Map<String, dynamic> map) {
    return ClothesItem(
      clothesId: map['clothes_id'] ?? 0,
      userId: map['user_id'] ?? 0,
      imagePath: map['image_path'] ?? map['image_url'] ?? '',
      cleanImagePath: map['clean_image_path'] ?? map['clean_image_url'],
      category: map['category'] ?? '상의',
      subCategory: map['sub_category'],
      color: map['color'],
      colorHex: map['color_hex'],
      season: map['season'],
      material: map['material'],
      pattern: map['pattern'],
      styleTags: map['style_tags'],
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'image_path': imagePath,
      'clean_image_path': cleanImagePath,
      'category': category,
      'sub_category': subCategory,
      'color': color,
      'color_hex': colorHex,
      'season': season,
      'material': material,
      'pattern': pattern,
      'style_tags': styleTags,
      'created_at': createdAt.toIso8601String(),
    };
    if (clothesId > 0) {
      map['clothes_id'] = clothesId;
    }
    return map;
  }

  // JSON compatibility
  factory ClothesItem.fromJson(Map<String, dynamic> json) => ClothesItem.fromMap(json);

  Map<String, dynamic> toJson() {
    final map = toMap();
    map['user_id'] = userId ?? 0;
    map['image_url'] = imagePath;
    map['clean_image_url'] = cleanImagePath;
    return map;
  }
}

class DetectedAttributes {
  final String? category;
  final String? subCategory;
  final String? color;
  final String? colorHex;
  final String? season;
  final String? pattern;
  final double confidence;
  final String categorySource;

  DetectedAttributes({
    this.category,
    this.subCategory,
    this.color,
    this.colorHex,
    this.season,
    this.pattern,
    this.confidence = 0.0,
    this.categorySource = 'unavailable',
  });

  factory DetectedAttributes.fromJson(Map<String, dynamic> json) {
    return DetectedAttributes(
      category: json['category'],
      subCategory: json['sub_category'],
      color: json['color'],
      colorHex: json['color_hex'],
      season: json['season'],
      pattern: json['pattern'],
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      categorySource: json['category_source'] ?? 'unavailable',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'category': category,
      'sub_category': subCategory,
      'color': color,
      'color_hex': colorHex,
      'season': season,
      'pattern': pattern,
      'confidence': confidence,
      'category_source': categorySource,
    };
  }
}
