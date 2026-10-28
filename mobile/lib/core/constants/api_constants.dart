class ApiConstants {
  // 로컬 안드로이드 에뮬레이터에서는 10.0.2.2, iOS 시뮬레이터/웹/실기기는 localhost 또는 PC IP
  // --dart-define=API_BASE_URL=http://<IP>:8000/api/v1 로 주입 가능
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  static const String fallbackLocalUrl = "http://localhost:8000/api/v1";

  static String get healthUrl {
    final uri = Uri.parse(baseUrl);
    final portStr = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$portStr/health';
  }

  // 1. Stateless AI Worker Endpoints (v2.0)
  static const String aiSegmentAndTag = "/ai/segment-and-tag";
  static const String aiRemoveBg = "/ai/remove-bg";

  // 2. Weather Proxy Endpoints
  static const String currentWeather = "/weather/current";

  // 3. System & Health
  static const String health = "/health";

  // Legacy fallback aliases
  static const String uploadImage = "/ai/segment-and-tag";
  static const String clothes = "/clothes";
  static const String outfits = "/outfits";
}
