import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/network/api_service.dart';
import '../models/weather_data.dart';
import '../models/recommendation_result.dart';

class WeatherState {
  final WeatherData? currentWeather;
  final List<RecommendedOutfit> todayRecommendations;
  final bool isLoading;
  final String? errorMessage;

  WeatherState({
    this.currentWeather,
    this.todayRecommendations = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  WeatherState copyWith({
    WeatherData? currentWeather,
    List<RecommendedOutfit>? todayRecommendations,
    bool? isLoading,
    String? errorMessage,
  }) {
    return WeatherState(
      currentWeather: currentWeather ?? this.currentWeather,
      todayRecommendations: todayRecommendations ?? this.todayRecommendations,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

class WeatherNotifier extends StateNotifier<WeatherState> {
  WeatherNotifier() : super(WeatherState()) {
    fetchWeatherAndRecommendations();
  }

  Future<void> fetchWeatherAndRecommendations() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final weatherRes = await apiService.getCurrentWeather();
      if (weatherRes.statusCode == 200) {
        final weather = WeatherData.fromJson(weatherRes.data);
        state = state.copyWith(currentWeather: weather);

        // Fetch outfit recommendations for current weather
        final recRes = await apiService.getTodayRecommendations(
          temperature: weather.temperature,
          feelsLike: weather.feelsLike,
          condition: weather.weatherCondition,
        );

        if (recRes.statusCode == 200) {
          final List<dynamic> recData = recRes.data;
          final recs = recData.map((e) => RecommendedOutfit.fromJson(e)).toList();
          state = state.copyWith(todayRecommendations: recs, isLoading: false);
          return;
        }
      }
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }
}

final weatherProvider = StateNotifierProvider<WeatherNotifier, WeatherState>((ref) {
  return WeatherNotifier();
});
