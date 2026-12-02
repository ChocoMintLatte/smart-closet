import 'dart:collection';
import 'package:dio/dio.dart';
import '../../core/constants/api_constants.dart';

class _WeatherCacheEntry {
  final Map<String, dynamic> payload;
  final DateTime expiresAt;

  const _WeatherCacheEntry({
    required this.payload,
    required this.expiresAt,
  });
}

/// Direct on-device weather service calling Open-Meteo (no API key or proxy server required).
class OnDeviceWeatherService {
  static const Duration defaultTtl = Duration(minutes: 30);
  static const int defaultMaxCacheSize = 64;
  static const double minValidTemperature = -60.0;
  static const double maxValidTemperature = 65.0;
  static const double minValidFeelsLike = -80.0;
  static const double maxValidFeelsLike = 80.0;
  static const double maxValidWindSpeed = 150.0;

  static const List<({double? low, double? high, String label, List<String> categories})>
      temperatureBrackets = [
    (
      low: 28.0,
      high: null,
      label: '28℃ 이상 (한여름)',
      categories: ['반팔', '민소매', '반바지', '린넨 셔츠', '샌들'],
    ),
    (
      low: 23.0,
      high: 28.0,
      label: '23℃ ~ 27℃ (초여름/늦봄)',
      categories: ['반팔', '얇은 셔츠', '면바지', '반바지'],
    ),
    (
      low: 20.0,
      high: 23.0,
      label: '20℃ ~ 22℃ (선선한 봄/가을)',
      categories: ['긴팔 티', '블라우스', '슬랙스', '얇은 가디건'],
    ),
    (
      low: 17.0,
      high: 20.0,
      label: '17℃ ~ 19℃ (가을/봄)',
      categories: ['얇은 니트', '맨투맨', '가디건', '청바지'],
    ),
    (
      low: 12.0,
      high: 17.0,
      label: '12℃ ~ 16℃ (환절기 쌀쌀함)',
      categories: ['자켓', '가디건', '야상', '청바지', '슬랙스'],
    ),
    (
      low: 9.0,
      high: 12.0,
      label: '9℃ ~ 11℃ (초겨울/늦가을)',
      categories: ['트렌치코트', '자켓', '도톰한 니트', '기모바지'],
    ),
    (
      low: 5.0,
      high: 9.0,
      label: '5℃ ~ 8℃ (겨울 시작)',
      categories: ['울 코트', '가죽 자켓', '히트텍', '니트'],
    ),
    (
      low: null,
      high: 5.0,
      label: '4℃ 이하 (한겨울 추위)',
      categories: ['롱패딩', '숏패딩', '두꺼운 코트', '목도리', '기모 의류'],
    ),
  ];

  final Dio _dio;
  final DateTime Function() _clock;
  final Duration _ttl;
  final int _maxCacheSize;
  final LinkedHashMap<String, _WeatherCacheEntry> _cache = LinkedHashMap();

  OnDeviceWeatherService({
    Dio? dio,
    DateTime Function()? clock,
    Duration ttl = defaultTtl,
    int maxCacheSize = defaultMaxCacheSize,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 12),
                headers: {'Accept': 'application/json'},
              ),
            ),
        _clock = clock ?? DateTime.now,
        _ttl = ttl,
        _maxCacheSize = maxCacheSize;

  void clearCache() => _cache.clear();

  static void validateCoordinates(double lat, double lon) {
    if (!lat.isFinite || !lon.isFinite) {
      throw const FormatException('위도와 경도는 유한한 숫자여야 합니다.');
    }
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
      throw const FormatException('위도는 -90~90, 경도는 -180~180 범위여야 합니다.');
    }
  }

  static String makeCacheKey(double lat, double lon) {
    double norm(double v) {
      final rounded = (v * 100).round() / 100.0;
      return rounded == 0.0 ? 0.0 : rounded;
    }

    return '${norm(lat).toStringAsFixed(2)},${norm(lon).toStringAsFixed(2)}';
  }

  static ({String condition, String description}) mapWmoCode(int code) {
    if (code == 0) return (condition: 'Clear', description: '맑음');
    if (code == 1 || code == 2) return (condition: 'Clouds', description: '구름 조금');
    if (code == 3) return (condition: 'Clouds', description: '흐림');
    if (code == 45 || code == 48) return (condition: 'Fog', description: '안개');
    if (const {51, 53, 55, 56, 57}.contains(code)) {
      return (condition: 'Drizzle', description: '이슬비');
    }
    if (const {61, 63, 65, 66, 67, 80, 81, 82}.contains(code)) {
      return (condition: 'Rain', description: '비');
    }
    if (const {71, 73, 75, 77, 85, 86}.contains(code)) {
      return (condition: 'Snow', description: '눈');
    }
    if (const {95, 96, 99}.contains(code)) {
      return (condition: 'Thunderstorm', description: '뇌우');
    }
    return (condition: 'Clouds', description: '흐림');
  }

  static ({String label, List<String> categories}) bracketForTemperature(double temp) {
    if (!temp.isFinite) {
      throw const FormatException('Temperature must be finite');
    }
    for (final b in temperatureBrackets) {
      if (b.low != null && temp < b.low!) continue;
      if (b.high != null && temp >= b.high!) continue;
      return (label: b.label, categories: List<String>.from(b.categories));
    }
    throw FormatException('Unclassifiable temperature: $temp');
  }

  static String _toUtcIso(DateTime dt) =>
      '${dt.toUtc().toIso8601String().split('.').first}Z';

  Future<Map<String, dynamic>> fetchCurrentWeather({
    double lat = 37.5665,
    double lon = 126.9780,
  }) async {
    validateCoordinates(lat, lon);
    final key = makeCacheKey(lat, lon);
    final now = _clock().toUtc();

    final cached = _cache[key];
    if (cached != null) {
      if (!now.isBefore(cached.expiresAt)) {
        _cache.remove(key);
      } else {
        // LRU refresh
        _cache.remove(key);
        _cache[key] = cached;
        return Map<String, dynamic>.from(cached.payload)..['cached'] = true;
      }
    }

    final response = await _dio.get<Map<String, dynamic>>(
      ApiConstants.openMeteoForecastUrl,
      queryParameters: {
        'latitude': lat,
        'longitude': lon,
        'current':
            'temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m',
        'wind_speed_unit': 'ms',
        'timezone': 'GMT',
      },
    );

    final body = response.data;
    if (response.statusCode != 200 || body == null) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
      );
    }

    final current = body['current'];
    if (current is! Map<String, dynamic>) {
      throw const FormatException('Open-Meteo current payload is missing');
    }

    final temp = (current['temperature_2m'] as num?)?.toDouble();
    final feelsLike = (current['apparent_temperature'] as num?)?.toDouble();
    final humidity = (current['relative_humidity_2m'] as num?)?.round();
    final windSpeed = (current['wind_speed_10m'] as num?)?.toDouble() ?? 0.0;
    final weatherCode = (current['weather_code'] as num?)?.toInt() ?? 3;
    if (temp == null ||
        !temp.isFinite ||
        temp < minValidTemperature ||
        temp > maxValidTemperature ||
        feelsLike == null ||
        !feelsLike.isFinite ||
        feelsLike < minValidFeelsLike ||
        feelsLike > maxValidFeelsLike ||
        humidity == null ||
        humidity < 0 ||
        humidity > 100 ||
        !windSpeed.isFinite ||
        windSpeed < 0 ||
        windSpeed > maxValidWindSpeed) {
      throw const FormatException('Abnormal or invalid numeric metrics from Open-Meteo');
    }

    final fetchedAt = _clock().toUtc();
    DateTime observedAt = fetchedAt;
    final rawTime = current['time'];
    if (rawTime is String && rawTime.trim().isNotEmpty) {
      final normalizedTime = rawTime.trim().endsWith('Z') || rawTime.contains('+')
          ? rawTime.trim()
          : '${rawTime.trim()}Z';
      observedAt = DateTime.tryParse(normalizedTime)?.toUtc() ?? fetchedAt;
    }

    final wmo = mapWmoCode(weatherCode);
    final bracket = bracketForTemperature(temp);
    final expiresAt = fetchedAt.add(_ttl);

    final payload = <String, dynamic>{
      'temperature': temp,
      'feels_like': feelsLike,
      'weather_condition': wmo.condition,
      'description': wmo.description,
      'humidity': humidity,
      'wind_speed': windSpeed,
      'temperature_bracket': bracket.label,
      'recommended_categories': bracket.categories,
      'observed_at': _toUtcIso(observedAt),
      'fetched_at': _toUtcIso(fetchedAt),
      'cache_expires_at': _toUtcIso(expiresAt),
      'cached': false,
      'location_name': null,
    };

    if (_maxCacheSize > 0) {
      _cache.removeWhere((_, entry) => !fetchedAt.isBefore(entry.expiresAt));
      while (_cache.length >= _maxCacheSize) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = _WeatherCacheEntry(
        payload: Map<String, dynamic>.from(payload),
        expiresAt: expiresAt,
      );
    }

    return payload;
  }
}

final onDeviceWeatherService = OnDeviceWeatherService();
