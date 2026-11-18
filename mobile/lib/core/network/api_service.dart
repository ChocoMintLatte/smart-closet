import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../constants/api_constants.dart';
import '../../models/ai_analysis_result.dart';

/// Network Client for Stateless AI Worker & Weather Proxy (Hybrid Local-First)
class ApiService {
  late final Dio _dio;

  static String normalizeBaseUrl(String raw) {
    final trimmed = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    return trimmed.endsWith('/api/v1') ? trimmed : '$trimmed/api/v1';
  }

  ApiService({Dio? dio}) {
    _dio = dio ??
        Dio(
          BaseOptions(
            baseUrl: normalizeBaseUrl(ApiConstants.baseUrl),
            connectTimeout: const Duration(seconds: 10),
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 30),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
          ),
        );
  }

  Dio get client => _dio;

  // 1. Health Check (using root health URL)
  Future<Response> checkHealth() async {
    return await _dio.get(ApiConstants.healthUrl);
  }

  // 2. Stateless AI: Background Removal + Attribute Tagging with CancelToken and Typed Result
  Future<AiAnalysisResult> segmentAndTag(File file, {CancelToken? cancelToken}) async {
    String fileName = file.path.split(Platform.pathSeparator).last;
    FormData formData = FormData.fromMap({
      "file": await MultipartFile.fromFile(file.path, filename: fileName),
    });

    final response = await _dio.post(
      ApiConstants.aiSegmentAndTag,
      data: formData,
      cancelToken: cancelToken,
      options: Options(contentType: 'multipart/form-data'),
    );

    final contentLengthStr = response.headers.value('content-length');
    if (contentLengthStr != null) {
      final length = int.tryParse(contentLengthStr);
      if (length != null && length > 12 * 1024 * 1024) {
        throw const FormatException('AI response size exceeds 12MB limit');
      }
    }

    if (response.data is! Map<String, dynamic>) {
      throw const FormatException('Expected JSON object in AI response');
    }

    return AiAnalysisResult.fromJson(response.data as Map<String, dynamic>);
  }

  // 3. Stateless AI: Pure Transparent PNG Binary Stream
  Future<Uint8List> removeBackground(File file, {CancelToken? cancelToken}) async {
    String fileName = file.path.split(Platform.pathSeparator).last;
    FormData formData = FormData.fromMap({
      "file": await MultipartFile.fromFile(file.path, filename: fileName),
    });

    Response<List<int>> response = await _dio.post<List<int>>(
      ApiConstants.aiRemoveBg,
      data: formData,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.bytes,
        contentType: 'multipart/form-data',
      ),
    );

    return Uint8List.fromList(response.data!);
  }

  // 4. Weather Proxy & 8 Temperature Brackets
  Future<Response> getCurrentWeather({double lat = 37.5665, double lon = 126.9780}) async {
    return await _dio.get(
      ApiConstants.currentWeather,
      queryParameters: {'lat': lat, 'lon': lon},
    );
  }

  // 5. Backward compatibility alias for previous UI flows
  Future<Response> uploadClothesImage(File file) async {
    String fileName = file.path.split(Platform.pathSeparator).last;
    FormData formData = FormData.fromMap({
      "file": await MultipartFile.fromFile(file.path, filename: fileName),
    });

    return await _dio.post(
      ApiConstants.aiSegmentAndTag,
      data: formData,
      options: Options(contentType: 'multipart/form-data'),
    );
  }

  // Legacy API fallbacks
  Future<Response> getClothes({String? category, String? season}) async {
    Map<String, dynamic> params = {};
    if (category != null && category.isNotEmpty) params['category'] = category;
    if (season != null && season.isNotEmpty) params['season'] = season;
    return await _dio.get(ApiConstants.clothes, queryParameters: params);
  }

  Future<Response> createClothes(Map<String, dynamic> data) async {
    return await _dio.post(ApiConstants.clothes, data: data);
  }

  Future<Response> getOutfits() async {
    return await _dio.get(ApiConstants.outfits);
  }

  Future<Response> getMatchingOutfits({required double temperature}) async {
    return await _dio.get(
      "${ApiConstants.outfits}/matching",
      queryParameters: {'temperature': temperature},
    );
  }

  Future<Response> getTodayRecommendations({
    required double temperature,
    required double feelsLike,
    required String condition,
  }) async {
    return await _dio.post(
      "/recommendations/today",
      data: {
        'temperature': temperature,
        'feels_like': feelsLike,
        'weather_condition': condition,
      },
    );
  }

  Future<Response> getPairRecommendations(int clothesId) async {
    return await _dio.post(
      "/recommendations/pair",
      data: {'clothes_id': clothesId},
    );
  }

  Future<Response> createOutfit(Map<String, dynamic> data) async {
    return await _dio.post(ApiConstants.outfits, data: data);
  }
}

final apiService = ApiService();
