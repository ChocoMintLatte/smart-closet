class WeatherData {
  final double temperature;
  final double feelsLike;
  final String weatherCondition;
  final String description;
  final int humidity;
  final double windSpeed;
  final String temperatureBracket;
  final List<String> recommendedCategories;
  final DateTime observedAt;
  final DateTime fetchedAt;
  final DateTime? cacheExpiresAt;
  final bool cached;
  final String? locationName;
  final bool isDefaultLocation;
  final double latitude;
  final double longitude;

  static const Duration defaultTtl = Duration(minutes: 30);

  WeatherData({
    required this.temperature,
    required this.feelsLike,
    required this.weatherCondition,
    required this.description,
    required this.humidity,
    required this.windSpeed,
    required this.temperatureBracket,
    required this.recommendedCategories,
    DateTime? observedAt,
    DateTime? fetchedAt,
    this.cacheExpiresAt,
    this.cached = false,
    this.locationName,
    this.isDefaultLocation = false,
    this.latitude = 37.5665,
    this.longitude = 126.9780,
  })  : observedAt = (observedAt ?? fetchedAt ?? DateTime.now()).toUtc(),
        fetchedAt = (fetchedAt ?? DateTime.now()).toUtc();

  /// Checks whether this weather observation has exceeded its 30-minute validity window.
  bool isExpired({DateTime? now, Duration ttl = defaultTtl}) {
    final referenceNow = (now ?? DateTime.now()).toUtc();
    final age = referenceNow.difference(fetchedAt.toUtc());
    return age >= ttl;
  }

  WeatherData copyWith({
    double? temperature,
    double? feelsLike,
    String? weatherCondition,
    String? description,
    int? humidity,
    double? windSpeed,
    String? temperatureBracket,
    List<String>? recommendedCategories,
    DateTime? observedAt,
    DateTime? fetchedAt,
    DateTime? cacheExpiresAt,
    bool? cached,
    String? locationName,
    bool? isDefaultLocation,
    double? latitude,
    double? longitude,
  }) {
    return WeatherData(
      temperature: temperature ?? this.temperature,
      feelsLike: feelsLike ?? this.feelsLike,
      weatherCondition: weatherCondition ?? this.weatherCondition,
      description: description ?? this.description,
      humidity: humidity ?? this.humidity,
      windSpeed: windSpeed ?? this.windSpeed,
      temperatureBracket: temperatureBracket ?? this.temperatureBracket,
      recommendedCategories:
          recommendedCategories ?? this.recommendedCategories,
      observedAt: observedAt ?? this.observedAt,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      cacheExpiresAt: cacheExpiresAt ?? this.cacheExpiresAt,
      cached: cached ?? this.cached,
      locationName: locationName ?? this.locationName,
      isDefaultLocation: isDefaultLocation ?? this.isDefaultLocation,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
    );
  }

  factory WeatherData.fromJson(
    Map<String, dynamic> json, {
    DateTime? now,
    bool isDefaultLocation = false,
    double latitude = 37.5665,
    double longitude = 126.9780,
  }) {
    final tempNum = json['temperature'];
    final feelsNum = json['feels_like'];
    if (tempNum is! num || feelsNum is! num) {
      throw const FormatException('Missing numeric temperature or feels_like');
    }
    final temp = tempNum.toDouble();
    final feels = feelsNum.toDouble();
    if (!temp.isFinite || !feels.isFinite) {
      throw const FormatException('Non-finite temperature values');
    }
    if (temp < -60.0 || temp > 65.0 || feels < -80.0 || feels > 80.0) {
      throw const FormatException('Weather metrics out of physical bounds');
    }

    final conditionRaw = json['weather_condition'];
    if (conditionRaw is! String || conditionRaw.trim().isEmpty) {
      throw const FormatException('Missing or empty weather_condition');
    }

    final descRaw = json['description'];
    if (descRaw is! String || descRaw.trim().isEmpty) {
      throw const FormatException('Missing or empty description');
    }

    final humidityRaw = json['humidity'];
    if (humidityRaw is! num || !humidityRaw.toDouble().isFinite) {
      throw const FormatException('Missing or non-numeric humidity');
    }
    final humidity = humidityRaw.toInt();
    if (humidity < 0 || humidity > 100) {
      throw const FormatException('Humidity out of valid range (0..100)');
    }

    final windRaw = json['wind_speed'];
    if (windRaw is! num || !windRaw.toDouble().isFinite) {
      throw const FormatException('Missing or non-numeric wind_speed');
    }
    final windSpeed = windRaw.toDouble();
    if (windSpeed < 0 || windSpeed > 150.0) {
      throw const FormatException('Wind speed out of valid range (0..150 m/s)');
    }

    final bracketRaw = json['temperature_bracket'];
    if (bracketRaw is! String || bracketRaw.trim().isEmpty) {
      throw const FormatException('Missing or empty temperature_bracket');
    }

    final categoriesRaw = json['recommended_categories'];
    if (categoriesRaw is! List) {
      throw const FormatException('Missing or invalid recommended_categories');
    }
    final recommendedCategories = <String>[];
    for (final entry in categoriesRaw) {
      if (entry is! String || entry.trim().isEmpty) {
        throw const FormatException('Invalid item in recommended_categories');
      }
      recommendedCategories.add(entry.trim());
    }

    final observedRaw = json['observed_at'];
    if (observedRaw is! String || observedRaw.trim().isEmpty) {
      throw const FormatException('Missing observed_at timestamp');
    }
    final parsedObserved = DateTime.tryParse(observedRaw.trim())?.toUtc();
    if (parsedObserved == null) {
      throw const FormatException('Invalid observed_at timestamp format');
    }

    final fetchedRaw = json['fetched_at'];
    if (fetchedRaw is! String || fetchedRaw.trim().isEmpty) {
      throw const FormatException('Missing fetched_at timestamp');
    }
    final parsedFetched = DateTime.tryParse(fetchedRaw.trim())?.toUtc();
    if (parsedFetched == null) {
      throw const FormatException('Invalid fetched_at timestamp format');
    }

    DateTime? parsedExpires;
    final expiresRaw = json['cache_expires_at'];
    if (expiresRaw != null) {
      if (expiresRaw is! String || expiresRaw.trim().isEmpty) {
        throw const FormatException('Invalid cache_expires_at timestamp');
      }
      parsedExpires = DateTime.tryParse(expiresRaw.trim())?.toUtc();
      if (parsedExpires == null) {
        throw const FormatException('Invalid cache_expires_at timestamp format');
      }
    }

    final cachedRaw = json['cached'];
    if (cachedRaw != null && cachedRaw is! bool) {
      throw const FormatException('Invalid cached flag');
    }

    final locNameRaw = json['location_name'];
    if (locNameRaw != null && locNameRaw is! String) {
      throw const FormatException('Invalid location_name');
    }

    return WeatherData(
      temperature: temp,
      feelsLike: feels,
      weatherCondition: conditionRaw.trim(),
      description: descRaw.trim(),
      humidity: humidity,
      windSpeed: windSpeed,
      temperatureBracket: bracketRaw.trim(),
      recommendedCategories: recommendedCategories,
      observedAt: parsedObserved,
      fetchedAt: parsedFetched,
      cacheExpiresAt: parsedExpires,
      cached: cachedRaw == true,
      locationName: (locNameRaw as String?)?.trim(),
      isDefaultLocation: isDefaultLocation,
      latitude: latitude,
      longitude: longitude,
    );
  }
}

class OutfitWeatherInfo {
  final int? weatherId;
  final int? outfitId;
  final double temperature;
  final double feelsLike;
  final String weatherCondition;
  final int? humidity;
  final double? windSpeed;
  final String? recordedDate;
  final DateTime? createdAt;

  OutfitWeatherInfo({
    this.weatherId,
    this.outfitId,
    required this.temperature,
    required this.feelsLike,
    required this.weatherCondition,
    this.humidity,
    this.windSpeed,
    this.recordedDate,
    this.createdAt,
  });

  /// Formats a local DateTime as YYYY-MM-DD.
  static String formatLocalDate(DateTime dateTime) {
    final local = dateTime.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Creates an immutable snapshot of current [WeatherData] for archiving with an outfit.
  factory OutfitWeatherInfo.fromWeatherData(
    WeatherData weather, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    return OutfitWeatherInfo(
      temperature: weather.temperature,
      feelsLike: weather.feelsLike,
      weatherCondition: weather.weatherCondition,
      humidity: weather.humidity,
      windSpeed: weather.windSpeed,
      recordedDate: formatLocalDate(current),
      createdAt: current.toUtc(),
    );
  }

  OutfitWeatherInfo copyWith({
    int? weatherId,
    int? outfitId,
    double? temperature,
    double? feelsLike,
    String? weatherCondition,
    int? humidity,
    double? windSpeed,
    String? recordedDate,
    DateTime? createdAt,
  }) {
    return OutfitWeatherInfo(
      weatherId: weatherId ?? this.weatherId,
      outfitId: outfitId ?? this.outfitId,
      temperature: temperature ?? this.temperature,
      feelsLike: feelsLike ?? this.feelsLike,
      weatherCondition: weatherCondition ?? this.weatherCondition,
      humidity: humidity ?? this.humidity,
      windSpeed: windSpeed ?? this.windSpeed,
      recordedDate: recordedDate ?? this.recordedDate,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory OutfitWeatherInfo.fromMap(Map<String, dynamic> map) {
    final tempRaw = map['temperature'];
    final feelsRaw = map['feels_like'];
    if (tempRaw is! num || feelsRaw is! num) {
      throw const FormatException('Missing numeric temperature or feels_like in OutfitWeatherInfo');
    }
    final temp = tempRaw.toDouble();
    final feels = feelsRaw.toDouble();
    if (!temp.isFinite || !feels.isFinite) {
      throw const FormatException('Non-finite temperature or feels_like in OutfitWeatherInfo');
    }
    final condRaw = map['weather_condition'];
    if (condRaw is! String || condRaw.trim().isEmpty) {
      throw const FormatException('Missing or empty weather_condition in OutfitWeatherInfo');
    }

    DateTime? parsedCreatedAt;
    final createdRaw = map['created_at'];
    if (createdRaw != null) {
      if (createdRaw is! String || createdRaw.trim().isEmpty) {
        throw const FormatException('Invalid created_at in OutfitWeatherInfo');
      }
      parsedCreatedAt = DateTime.tryParse(createdRaw.trim())?.toUtc();
      if (parsedCreatedAt == null) {
        throw const FormatException('Invalid created_at timestamp format in OutfitWeatherInfo');
      }
    }

    return OutfitWeatherInfo(
      weatherId: map['weather_id'] as int?,
      outfitId: map['outfit_id'] as int?,
      temperature: temp,
      feelsLike: feels,
      weatherCondition: condRaw.trim(),
      humidity: (map['humidity'] as num?)?.toInt(),
      windSpeed: (map['wind_speed'] as num?)?.toDouble(),
      recordedDate: map['recorded_date'] as String?,
      createdAt: parsedCreatedAt,
    );
  }

  Map<String, dynamic> toMap({required int outfitId, DateTime? now}) {
    final current = now ?? DateTime.now();
    final map = <String, dynamic>{
      'outfit_id': outfitId,
      'temperature': temperature,
      'feels_like': feelsLike,
      'weather_condition': weatherCondition.trim(),
      'humidity': humidity,
      'wind_speed': windSpeed,
      'recorded_date': (recordedDate != null && recordedDate!.trim().isNotEmpty)
          ? recordedDate!.trim()
          : formatLocalDate(current),
      'created_at': (createdAt ?? current).toUtc().toIso8601String(),
    };
    if (weatherId != null && weatherId! > 0) {
      map['weather_id'] = weatherId;
    }
    return map;
  }

  factory OutfitWeatherInfo.fromJson(Map<String, dynamic> json) {
    return OutfitWeatherInfo.fromMap(json);
  }

  Map<String, dynamic> toJson() {
    return {
      if (weatherId != null) 'weather_id': weatherId,
      if (outfitId != null) 'outfit_id': outfitId,
      'temperature': temperature,
      'feels_like': feelsLike,
      'weather_condition': weatherCondition,
      'humidity': humidity,
      'wind_speed': windSpeed,
      'recorded_date': recordedDate,
      if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    };
  }
}
