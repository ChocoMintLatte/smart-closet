import 'dart:io';
import 'package:dio/dio.dart';
import '../constants/api_constants.dart';
import '../../models/ai_analysis_result.dart';
import '../../services/vision/on_device_vision_service.dart';
import '../../services/weather/on_device_weather_service.dart';

/// On-device facade for local vision segmentation/tagging and direct Open-Meteo weather.
class ApiService {
  final OnDeviceVisionService _vision;
  final OnDeviceWeatherService _weather;

  ApiService({
    Dio? dio,
    OnDeviceVisionService? visionService,
    OnDeviceWeatherService? weatherService,
  })  : _vision = visionService ?? onDeviceVisionService,
        _weather = weatherService ??
            (dio != null
                ? OnDeviceWeatherService(dio: dio)
                : onDeviceWeatherService);

  Future<AiAnalysisResult> segmentAndTag(
    File file, {
    CancelToken? cancelToken,
  }) {
    return _vision.segmentAndTag(file, cancelToken: cancelToken);
  }

  Future<Response> getCurrentWeather({
    double lat = 37.5665,
    double lon = 126.9780,
  }) async {
    final data = await _weather.fetchCurrentWeather(lat: lat, lon: lon);
    return Response(
      requestOptions: RequestOptions(path: ApiConstants.openMeteoForecastUrl),
      statusCode: 200,
      data: data,
    );
  }
}

final apiService = ApiService();
