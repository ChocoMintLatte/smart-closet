import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_closet/models/ai_analysis_result.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/services/vision/on_device_vision_service.dart';
import 'package:smart_closet/services/weather/on_device_weather_service.dart';

Uint8List _rgbaBuffer(
  int width,
  int height, {
  required (int r, int g, int b, int a) Function(int x, int y) pixelAt,
}) {
  final out = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final (r, g, b, a) = pixelAt(x, y);
      final off = (y * width + x) * 4;
      out[off] = r;
      out[off + 1] = g;
      out[off + 2] = b;
      out[off + 3] = a;
    }
  }
  return out;
}

class _StubHttpClientAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubHttpClientAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OnDeviceVisionService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('on_device_vision_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('K-Means extracts dominant color ignoring transparent pixels and classifies bbox category', () {
      // Top-like square garment (60x60) in Navy over transparent green background
      final topRgba = _rgbaBuffer(
        100,
        100,
        pixelAt: (x, y) {
          if (x >= 20 && x < 80 && y >= 20 && y < 80) {
            return (20, 30, 70, 255); // Navy
          }
          return (0, 255, 0, 0); // Transparent green ignored
        },
      );
      final topAttrs = OnDeviceVisionService.analyzeRgba(topRgba, 100, 100);
      expect(topAttrs.color, equals('Navy'));
      expect(topAttrs.colorHex, equals('#141E46'));
      expect(topAttrs.category, equals('상의'));
      expect(topAttrs.categorySource, equals('heuristic'));

      // Multicolor 70% Red / 30% Blue picks Red (not muddy purple average)
      final multiRgba = _rgbaBuffer(
        100,
        100,
        pixelAt: (x, y) {
          if (x >= 20 && x < 60 && y >= 10 && y < 90) {
            // h=80, w=40 -> ratio 2.0 -> 하의
            return y < 66 ? (200, 40, 40, 255) : (40, 100, 200, 255);
          }
          return (0, 0, 0, 0);
        },
      );
      final bottomAttrs = OnDeviceVisionService.analyzeRgba(multiRgba, 100, 100);
      expect(bottomAttrs.color, equals('Red'));
      expect(bottomAttrs.category, equals('하의'));
      expect(bottomAttrs.categorySource, equals('heuristic'));

      // Wide garment (ratio < 0.8) leaves category null/unavailable
      final wideRgba = _rgbaBuffer(
        120,
        100,
        pixelAt: (x, y) => (x >= 10 && x < 110 && y >= 35 && y < 65)
            ? (245, 245, 245, 255)
            : (0, 0, 0, 0),
      );
      final wideAttrs = OnDeviceVisionService.analyzeRgba(wideRgba, 120, 100);
      expect(wideAttrs.color, equals('White'));
      expect(wideAttrs.category, isNull);
      expect(wideAttrs.categorySource, equals('unavailable'));
    });

    test('removes solid white outer background via fallback and preserves pre-cutout transparent PNG', () async {
      final solidBgRgba = _rgbaBuffer(
        120,
        120,
        pixelAt: (x, y) {
          if (x >= 30 && x < 90 && y >= 30 && y < 90) {
            return (40, 100, 200, 255); // Blue square
          }
          return (255, 255, 255, 255);
        },
      );
      final solidFile = File(p.join(tempDir.path, 'solid.png'))
        ..writeAsBytesSync(OnDeviceVisionService.encodeRgbaPng(solidBgRgba, 120, 120));

      final service = OnDeviceVisionService(isAndroidOverride: false);
      final res = await service.segmentAndTag(solidFile);

      validatePngStructure(res.cleanPngBytes, maxDimension: 1080);
      expect(res.detectedAttributes.color, equals('Blue'));
      expect(res.detectedAttributes.category, equals('상의'));

      final decodedClean = await service.decodeRgba(res.cleanPngBytes);
      // Corner pixel (0,0) must now be transparent, center (60,60) opaque
      expect(decodedClean.rgba[3], equals(0));
      final centerAlpha = decodedClean.rgba[(60 * 120 + 60) * 4 + 3];
      expect(centerAlpha, equals(255));

      // Pre-cutout transparent sticker must preserve original transparency directly
      final stickerRgba = _rgbaBuffer(
        100,
        100,
        pixelAt: (x, y) => (x >= 25 && x < 75 && y >= 25 && y < 75)
            ? (200, 40, 40, 255)
            : (0, 0, 0, 0),
      );
      final stickerFile = File(p.join(tempDir.path, 'sticker.png'))
        ..writeAsBytesSync(OnDeviceVisionService.encodeRgbaPng(stickerRgba, 100, 100));
      final stickerRes = await service.segmentAndTag(stickerFile);
      expect(stickerRes.detectedAttributes.color, equals('Red'));
      expect(stickerRes.detectedAttributes.category, equals('상의'));
    });

    test('uses Android MethodChannel when available and falls back cleanly on PlatformException', () async {
      const channel = MethodChannel('test.smartcloset/vision_channel');
      final inputFile = File(p.join(tempDir.path, 'shirt.png'))
        ..writeAsBytesSync(
          OnDeviceVisionService.encodeRgbaPng(
            _rgbaBuffer(
              100,
              100,
              pixelAt: (x, y) => (x >= 20 && x < 80 && y >= 20 && y < 80)
                  ? (255, 215, 0, 255) // Yellow
                  : (250, 250, 250, 255),
            ),
            100,
            100,
          ),
        );

      final nativeCutoutBytes = OnDeviceVisionService.encodeRgbaPng(
        _rgbaBuffer(
          100,
          100,
          pixelAt: (x, y) => (x >= 25 && x < 75 && y >= 15 && y < 85)
              ? (34, 139, 34, 255) // Green from native ML Kit
              : (0, 0, 0, 0),
        ),
        100,
        100,
      );

      bool shouldThrowPlatform = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, equals('segmentForeground'));
        if (shouldThrowPlatform) {
          throw PlatformException(code: 'MLKIT_UNAVAILABLE', message: 'No GMS');
        }
        return nativeCutoutBytes;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = OnDeviceVisionService(
        channel: channel,
        isAndroidOverride: true,
      );

      final nativeRes = await service.segmentAndTag(inputFile);
      expect(nativeRes.detectedAttributes.color, equals('Green'));

      shouldThrowPlatform = true;
      final fallbackRes = await service.segmentAndTag(inputFile);
      expect(fallbackRes.detectedAttributes.color, equals('Yellow'));
    });

    test('rejects empty files and respects CancelToken', () async {
      final emptyFile = File(p.join(tempDir.path, 'empty.png'))..writeAsBytesSync([]);
      final service = OnDeviceVisionService(isAndroidOverride: false);
      await expectLater(service.segmentAndTag(emptyFile), throwsFormatException);

      final token = CancelToken()..cancel('user aborted');
      await expectLater(
        service.segmentAndTag(emptyFile, cancelToken: token),
        throwsA(isA<DioException>()),
      );
    });

    test('W10-01: rejects pitch-dark photos while allowing black garment on normal bright background', () async {
      final darkRgba = _rgbaBuffer(
        100,
        100,
        pixelAt: (x, y) => (5, 5, 6, 255),
      );
      expect(OnDeviceVisionService.isTooDarkRgba(darkRgba, 100, 100), isTrue);

      final darkFile = File(p.join(tempDir.path, 'dark.png'))
        ..writeAsBytesSync(OnDeviceVisionService.encodeRgbaPng(darkRgba, 100, 100));
      final vision = OnDeviceVisionService(isAndroidOverride: false);

      await expectLater(
        vision.segmentAndTag(darkFile),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('사진이 너무 어두워'),
          ),
        ),
      );

      final blackGarmentRgba = _rgbaBuffer(
        120,
        120,
        pixelAt: (x, y) {
          if (x >= 30 && x < 90 && y >= 25 && y < 95) {
            return (22, 22, 24, 255);
          }
          return (242, 242, 242, 255);
        },
      );
      expect(
        OnDeviceVisionService.isTooDarkRgba(blackGarmentRgba, 120, 120),
        isFalse,
      );

      final coatFile = File(p.join(tempDir.path, 'black_coat.png'))
        ..writeAsBytesSync(
          OnDeviceVisionService.encodeRgbaPng(blackGarmentRgba, 120, 120),
        );
      final coatResult = await vision.segmentAndTag(coatFile);
      expect(coatResult.detectedAttributes.color, equals('Black'));
      expect(coatResult.detectedAttributes.category, equals('상의'));
    });

    test('W10-01: throws clear Korean FormatException for corrupt image bytes', () async {
      final corruptFile = File(p.join(tempDir.path, 'corrupt.jpg'))
        ..writeAsBytesSync(utf8.encode('not-a-valid-image-payload-12345'));
      final vision = OnDeviceVisionService(isAndroidOverride: false);

      await expectLater(
        vision.segmentAndTag(corruptFile),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('이미지 파일을 읽을 수 없습니다'),
          ),
        ),
      );
    });

    test('W10-01: falls back to pure-Dart flood fill when Android MethodChannel returns empty transparent cutout', () async {
      const channel = MethodChannel('test.smartcloset/w10_empty_fg');
      final inputFile = File(p.join(tempDir.path, 'shirt.png'))
        ..writeAsBytesSync(
          OnDeviceVisionService.encodeRgbaPng(
            _rgbaBuffer(
              100,
              100,
              pixelAt: (x, y) => (x >= 20 && x < 80 && y >= 20 && y < 80)
                  ? (40, 100, 200, 255)
                  : (250, 250, 250, 255),
            ),
            100,
            100,
          ),
        );

      final emptyTransparentPng = OnDeviceVisionService.encodeRgbaPng(
        _rgbaBuffer(100, 100, pixelAt: (x, y) => (0, 0, 0, 0)),
        100,
        100,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => emptyTransparentPng);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final vision = OnDeviceVisionService(
        channel: channel,
        isAndroidOverride: true,
      );
      final res = await vision.segmentAndTag(inputFile);
      expect(res.detectedAttributes.color, equals('Blue'));
      expect(res.detectedAttributes.category, equals('상의'));
    });
  });

  group('OnDeviceWeatherService (Open-Meteo Direct)', () {
    test('transforms Open-Meteo response into WeatherData contract and maps WMO codes & brackets', () async {
      var now = DateTime.utc(2026, 11, 25, 4, 0, 0);
      int upstreamCalls = 0;

      final dio = Dio();
      dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
        upstreamCalls++;
        expect(options.uri.host, equals('api.open-meteo.com'));
        return ResponseBody.fromString(
          jsonEncode({
            'current': {
              'time': '2026-11-25T04:00',
              'temperature_2m': 18.5,
              'apparent_temperature': 17.1,
              'relative_humidity_2m': 48,
              'weather_code': 61,
              'wind_speed_10m': 3.2,
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = OnDeviceWeatherService(
        dio: dio,
        clock: () => now,
      );

      final json1 = await service.fetchCurrentWeather(lat: 37.5665, lon: 126.9780);
      expect(upstreamCalls, equals(1));
      expect(json1['cached'], isFalse);

      final parsed = WeatherData.fromJson(json1, now: now);
      expect(parsed.temperature, equals(18.5));
      expect(parsed.feelsLike, equals(17.1));
      expect(parsed.weatherCondition, equals('Rain'));
      expect(parsed.description, equals('비'));
      expect(parsed.humidity, equals(48));
      expect(parsed.windSpeed, equals(3.2));
      expect(parsed.temperatureBracket, equals('17℃ ~ 19℃ (가을/봄)'));

      // Within 30m TTL with ~1.1km rounded coords -> cache hit
      now = now.add(const Duration(minutes: 29));
      final json2 = await service.fetchCurrentWeather(lat: 37.569, lon: 126.981);
      expect(upstreamCalls, equals(1));
      expect(json2['cached'], isTrue);
      expect(json2['fetched_at'], equals(json1['fetched_at']));

      // At 30m boundary -> cache expired, fetches again
      now = now.add(const Duration(minutes: 1));
      final json3 = await service.fetchCurrentWeather(lat: 37.5665, lon: 126.9780);
      expect(upstreamCalls, equals(2));
      expect(json3['cached'], isFalse);
    });

    test('validates coordinates, brackets, and never caches errors', () async {
      expect(
        () => OnDeviceWeatherService.validateCoordinates(91.0, 127.0),
        throwsFormatException,
      );
      expect(
        () => OnDeviceWeatherService.validateCoordinates(double.nan, 127.0),
        throwsFormatException,
      );
      expect(
        OnDeviceWeatherService.bracketForTemperature(28.0).label,
        equals('28℃ 이상 (한여름)'),
      );
      expect(
        OnDeviceWeatherService.bracketForTemperature(4.9).label,
        equals('4℃ 이하 (한겨울 추위)'),
      );
      expect(OnDeviceWeatherService.mapWmoCode(0).condition, equals('Clear'));
      expect(OnDeviceWeatherService.mapWmoCode(73).condition, equals('Snow'));
      expect(OnDeviceWeatherService.mapWmoCode(95).condition, equals('Thunderstorm'));

      int calls = 0;
      bool fail = true;
      final dio = Dio();
      dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
        calls++;
        if (fail) {
          return ResponseBody.fromString('error', 502);
        }
        return ResponseBody.fromString(
          jsonEncode({
            'current': {
              'time': '2026-11-25T04:00',
              'temperature_2m': 10.0,
              'apparent_temperature': 8.5,
              'relative_humidity_2m': 50,
              'weather_code': 0,
              'wind_speed_10m': 1.5,
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = OnDeviceWeatherService(dio: dio);
      await expectLater(
        service.fetchCurrentWeather(lat: 37.56, lon: 126.97),
        throwsA(isA<DioException>()),
      );
      expect(calls, equals(1));

      fail = false;
      final recovered = await service.fetchCurrentWeather(lat: 37.56, lon: 126.97);
      expect(calls, equals(2));
      expect(recovered['weather_condition'], equals('Clear'));
    });
  });
}
