class WeatherData {
  final double temperature;
  final double feelsLike;
  final String weatherCondition;
  final String description;
  final int humidity;
  final double windSpeed;
  final String temperatureBracket;
  final List<String> recommendedCategories;

  WeatherData({
    required this.temperature,
    required this.feelsLike,
    required this.weatherCondition,
    required this.description,
    required this.humidity,
    required this.windSpeed,
    required this.temperatureBracket,
    required this.recommendedCategories,
  });

  factory WeatherData.fromJson(Map<String, dynamic> json) {
    return WeatherData(
      temperature: (json['temperature'] as num?)?.toDouble() ?? 20.0,
      feelsLike: (json['feels_like'] as num?)?.toDouble() ?? 20.0,
      weatherCondition: json['weather_condition'] ?? 'Clear',
      description: json['description'] ?? '맑음',
      humidity: json['humidity'] ?? 50,
      windSpeed: (json['wind_speed'] as num?)?.toDouble() ?? 2.0,
      temperatureBracket: json['temperature_bracket'] ?? '20℃ ~ 22℃',
      recommendedCategories: (json['recommended_categories'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }
}

class OutfitWeatherInfo {
  final double temperature;
  final double feelsLike;
  final String weatherCondition;
  final int? humidity;
  final double? windSpeed;
  final String? recordedDate;

  OutfitWeatherInfo({
    required this.temperature,
    required this.feelsLike,
    required this.weatherCondition,
    this.humidity,
    this.windSpeed,
    this.recordedDate,
  });

  factory OutfitWeatherInfo.fromJson(Map<String, dynamic> json) {
    return OutfitWeatherInfo(
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
      feelsLike: (json['feels_like'] as num?)?.toDouble() ?? 0.0,
      weatherCondition: json['weather_condition'] ?? 'Clear',
      humidity: json['humidity'],
      windSpeed: (json['wind_speed'] as num?)?.toDouble(),
      recordedDate: json['recorded_date'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'temperature': temperature,
      'feels_like': feelsLike,
      'weather_condition': weatherCondition,
      'humidity': humidity,
      'wind_speed': windSpeed,
      'recorded_date': recordedDate,
    };
  }
}
