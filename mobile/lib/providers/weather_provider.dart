import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/location/location_service.dart';
import '../core/network/api_service.dart';
import '../models/recommendation_result.dart';
import '../models/weather_data.dart';

enum WeatherLoadStatus {
  initial,
  loading,
  success,
  stale,
  error,
}

const _unchanged = Object();

class WeatherState {
  final WeatherLoadStatus status;
  final WeatherData? currentWeather;
  final List<RecommendedOutfit> todayRecommendations;
  final bool isLoading;
  final bool isUsingDefaultLocation;
  final LocationFailureReason? locationFailure;
  final String? locationMessage;
  final String? errorMessage;

  const WeatherState({
    this.status = WeatherLoadStatus.initial,
    this.currentWeather,
    this.todayRecommendations = const [],
    this.isLoading = false,
    this.isUsingDefaultLocation = false,
    this.locationFailure,
    this.locationMessage,
    this.errorMessage,
  });

  /// True when displaying previously fetched weather after a refresh failure.
  bool get isStale => status == WeatherLoadStatus.stale;

  /// True when weather was fetched successfully, is not stale, and is within its 30-minute TTL.
  bool isWeatherFresh({
    DateTime? now,
    Duration ttl = WeatherData.defaultTtl,
  }) {
    final weather = currentWeather;
    if (weather == null) return false;
    if (isStale) return false;
    return !weather.isExpired(now: now, ttl: ttl);
  }

  /// Returns current weather only if it is fresh and valid for automatic attachment to a new outfit.
  /// Expired or stale weather is never automatically saved as current weather.
  WeatherData? usableWeatherForNewOutfit({
    DateTime? now,
    Duration ttl = WeatherData.defaultTtl,
  }) {
    return isWeatherFresh(now: now, ttl: ttl) ? currentWeather : null;
  }

  WeatherState copyWith({
    WeatherLoadStatus? status,
    Object? currentWeather = _unchanged,
    List<RecommendedOutfit>? todayRecommendations,
    bool? isLoading,
    bool? isUsingDefaultLocation,
    Object? locationFailure = _unchanged,
    Object? locationMessage = _unchanged,
    Object? errorMessage = _unchanged,
  }) {
    return WeatherState(
      status: status ?? this.status,
      currentWeather: identical(currentWeather, _unchanged)
          ? this.currentWeather
          : currentWeather as WeatherData?,
      todayRecommendations: todayRecommendations ?? this.todayRecommendations,
      isLoading: isLoading ?? this.isLoading,
      isUsingDefaultLocation:
          isUsingDefaultLocation ?? this.isUsingDefaultLocation,
      locationFailure: identical(locationFailure, _unchanged)
          ? this.locationFailure
          : locationFailure as LocationFailureReason?,
      locationMessage: identical(locationMessage, _unchanged)
          ? this.locationMessage
          : locationMessage as String?,
      errorMessage: identical(errorMessage, _unchanged)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

class WeatherNotifier extends StateNotifier<WeatherState> {
  final ApiService _api;
  final LocationService _locationService;
  final DateTime Function() _clock;
  int _requestId = 0;

  WeatherNotifier({
    ApiService? api,
    LocationService? location,
    DateTime Function()? clock,
    bool loadImmediately = true,
  })  : _api = api ?? apiService,
        _locationService = location ?? locationService,
        _clock = clock ?? DateTime.now,
        super(const WeatherState()) {
    if (loadImmediately) {
      fetchWeather();
    }
  }

  DateTime get currentNow => _clock();

  static String _extractErrorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is Map<String, dynamic> && detail['message'] is String) {
          return detail['message'] as String;
        }
        if (detail is String && detail.isNotEmpty) {
          return detail;
        }
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '날씨 서버 응답 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.';
      }
      return '날씨 정보를 불러오지 못했습니다. 네트워크 연결을 확인해 주세요.';
    }
    if (error is FormatException) {
      return '날씨 응답 형식이 올바르지 않습니다.';
    }
    return '날씨 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.';
  }

  /// Fetches current weather using GPS or default Seoul coordinates.
  /// Decoupled from server recommendation API calls so recommendation errors never fail weather.
  /// Uses [_requestId] to ignore late responses from superseded requests.
  Future<void> fetchWeather({
    bool useSeoulFallback = false,
    double? lat,
    double? lon,
  }) async {
    if (!mounted) return;
    final requestId = ++_requestId;

    state = state.copyWith(
      status: state.currentWeather != null
          ? state.status
          : WeatherLoadStatus.loading,
      isLoading: true,
      errorMessage: null,
    );

    LocationCoordinates targetCoords;
    LocationFailureReason? locFailure = state.locationFailure;
    String? locMessage = state.locationMessage;

    if (lat != null && lon != null) {
      targetCoords = LocationCoordinates(
        latitude: lat,
        longitude: lon,
        isDefaultSeoul: useSeoulFallback,
      );
      if (!useSeoulFallback) {
        locFailure = null;
        locMessage = null;
      }
    } else if (useSeoulFallback) {
      targetCoords = LocationCoordinates.seoulDefault;
    } else {
      final locResult = await _locationService.getCurrentLocation();
      if (!mounted || requestId != _requestId) return;

      if (!locResult.isSuccess || locResult.coordinates == null) {
        final hasPrev = state.currentWeather != null;
        state = state.copyWith(
          status: hasPrev ? WeatherLoadStatus.stale : WeatherLoadStatus.error,
          isLoading: false,
          locationFailure: locResult.failureReason,
          locationMessage: locResult.message,
          errorMessage: locResult.message ?? '현재 위치를 확인하지 못했습니다.',
        );
        return;
      }

      targetCoords = locResult.coordinates!;
      locFailure = null;
      locMessage = null;
    }

    try {
      final weatherRes = await _api.getCurrentWeather(
        lat: targetCoords.latitude,
        lon: targetCoords.longitude,
      );
      if (!mounted || requestId != _requestId) return;

      if (weatherRes.statusCode == 200 &&
          weatherRes.data is Map<String, dynamic>) {
        final weather = WeatherData.fromJson(
          weatherRes.data as Map<String, dynamic>,
          now: _clock(),
          isDefaultLocation: targetCoords.isDefaultSeoul,
          latitude: targetCoords.latitude,
          longitude: targetCoords.longitude,
        );
        state = state.copyWith(
          status: WeatherLoadStatus.success,
          currentWeather: weather,
          isLoading: false,
          isUsingDefaultLocation: targetCoords.isDefaultSeoul,
          locationFailure: locFailure,
          locationMessage: locMessage,
          errorMessage: null,
        );
        return;
      }

      final hasPrev = state.currentWeather != null;
      state = state.copyWith(
        status: hasPrev ? WeatherLoadStatus.stale : WeatherLoadStatus.error,
        isLoading: false,
        errorMessage: '날씨 정보를 불러오지 못했습니다.',
      );
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      final hasPrev = state.currentWeather != null;
      state = state.copyWith(
        status: hasPrev ? WeatherLoadStatus.stale : WeatherLoadStatus.error,
        isLoading: false,
        errorMessage: _extractErrorMessage(e),
      );
    }
  }

  /// Explicitly queries weather using Seoul default coordinates (37.5665, 126.9780).
  Future<void> fetchWeatherForSeoulDefault() {
    return fetchWeather(useSeoulFallback: true);
  }

  /// Backward-compatible alias for UI refresh buttons.
  Future<void> fetchWeatherAndRecommendations() {
    return fetchWeather(useSeoulFallback: state.isUsingDefaultLocation);
  }
}

final weatherProvider =
    StateNotifierProvider<WeatherNotifier, WeatherState>((ref) {
  return WeatherNotifier();
});
