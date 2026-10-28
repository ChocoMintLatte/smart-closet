import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/outfit_dao.dart';
import 'package:smart_closet/core/location/location_service.dart';
import 'package:smart_closet/core/network/api_service.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/outfit.dart';
import 'package:smart_closet/models/weather_data.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/providers/outfit_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';
import 'package:smart_closet/screens/closet_screen.dart';
import 'package:smart_closet/screens/home_screen.dart';
import 'package:smart_closet/screens/weather_outfit_screen.dart';

class _FakeWeatherApi extends ApiService {
  Future<Response> Function(double lat, double lon)? onGetWeather;
  int recommendationCallCount = 0;

  _FakeWeatherApi({this.onGetWeather});

  @override
  Future<Response> getCurrentWeather({
    double lat = 37.5665,
    double lon = 126.9780,
  }) async {
    if (onGetWeather != null) {
      return await onGetWeather!(lat, lon);
    }
    throw DioException(
      requestOptions: RequestOptions(path: '/weather/current'),
      type: DioExceptionType.connectionError,
    );
  }

  @override
  Future<Response> getTodayRecommendations({
    required double temperature,
    required double feelsLike,
    required String condition,
  }) async {
    recommendationCallCount++;
    throw DioException(
      requestOptions: RequestOptions(path: '/recommendations/today'),
      type: DioExceptionType.badResponse,
    );
  }
}

Position _makePosition(double lat, double lon) {
  return Position(
    latitude: lat,
    longitude: lon,
    timestamp: DateTime.utc(2026, 10, 28, 5, 0, 0),
    accuracy: 10.0,
    altitude: 0.0,
    altitudeAccuracy: 0.0,
    heading: 0.0,
    headingAccuracy: 0.0,
    speed: 0.0,
    speedAccuracy: 0.0,
  );
}

Map<String, dynamic> _weatherPayload({
  double temp = 18.2,
  double feelsLike = 17.5,
  String condition = 'Clear',
  String description = '맑음',
  String bracket = '17℃ ~ 19℃ (가을/봄)',
  String fetchedAt = '2026-10-28T05:00:00Z',
}) {
  return {
    'temperature': temp,
    'feels_like': feelsLike,
    'weather_condition': condition,
    'description': description,
    'humidity': 50,
    'wind_speed': 2.0,
    'temperature_bracket': bracket,
    'recommended_categories': ['얇은 니트', '맨투맨', '가디건', '청바지'],
    'observed_at': fetchedAt,
    'fetched_at': fetchedAt,
    'cache_expires_at': '2026-10-28T05:30:00Z',
    'cached': false,
    'location_name': 'Seoul',
  };
}

void main() {
  sqfliteFfiInit();

  group('Step 2 & 5: LocationService and WeatherNotifier State Machine Tests', () {
    test('handles permission denied, deniedForever, serviceDisabled, timeout, and Seoul default fallback', () async {
      // 1. Service disabled
      final disabledLoc = LocationService(
        isLocationServiceEnabled: () async => false,
      );
      final resDisabled = await disabledLoc.getCurrentLocation();
      expect(resDisabled.isSuccess, isFalse);
      expect(resDisabled.failureReason, equals(LocationFailureReason.serviceDisabled));

      // 2. Permission denied
      final deniedLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.denied,
        requestPermission: () async => LocationPermission.denied,
      );
      final resDenied = await deniedLoc.getCurrentLocation();
      expect(resDenied.isSuccess, isFalse);
      expect(resDenied.failureReason, equals(LocationFailureReason.permissionDenied));

      // 3. Permission deniedForever
      final foreverLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.deniedForever,
      );
      final resForever = await foreverLoc.getCurrentLocation();
      expect(resForever.isSuccess, isFalse);
      expect(resForever.failureReason, equals(LocationFailureReason.permissionDeniedForever));

      // 4. Timeout
      final timeoutLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.whileInUse,
        getCurrentPosition: () => Completer<Position>().future,
        timeout: const Duration(milliseconds: 20),
      );
      final resTimeout = await timeoutLoc.getCurrentLocation();
      expect(resTimeout.isSuccess, isFalse);
      expect(resTimeout.failureReason, equals(LocationFailureReason.timeout));

      // 5. WeatherNotifier records location failure and succeeds when user requests Seoul default location
      double? requestedLat;
      double? requestedLon;
      final fakeApi = _FakeWeatherApi(
        onGetWeather: (lat, lon) async {
          requestedLat = lat;
          requestedLon = lon;
          return Response(
            requestOptions: RequestOptions(path: '/weather/current'),
            statusCode: 200,
            data: _weatherPayload(temp: 19.0),
          );
        },
      );

      final now = DateTime.utc(2026, 10, 28, 5, 5, 0);
      final notifier = WeatherNotifier(
        api: fakeApi,
        location: deniedLoc,
        clock: () => now,
        loadImmediately: false,
      );
      addTearDown(notifier.dispose);

      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.error));
      expect(notifier.state.locationFailure, equals(LocationFailureReason.permissionDenied));
      expect(notifier.state.currentWeather, isNull);

      // Query using Seoul default location
      await notifier.fetchWeatherForSeoulDefault();
      expect(notifier.state.status, equals(WeatherLoadStatus.success));
      expect(notifier.state.isUsingDefaultLocation, isTrue);
      expect(notifier.state.currentWeather, isNotNull);
      expect(notifier.state.currentWeather!.isDefaultLocation, isTrue);
      expect(requestedLat, equals(37.5665));
      expect(requestedLon, equals(126.9780));
      // Verify decoupled from recommendation API
      expect(fakeApi.recommendationCallCount, equals(0));
    });

    test('refresh failure preserves previous weather as stale, and expired/stale weather is rejected for new outfit attachment', () async {
      bool shouldFail = false;
      final fakeApi = _FakeWeatherApi(
        onGetWeather: (lat, lon) async {
          if (shouldFail) {
            throw DioException(
              requestOptions: RequestOptions(path: '/weather/current'),
              type: DioExceptionType.connectionTimeout,
            );
          }
          return Response(
            requestOptions: RequestOptions(path: '/weather/current'),
            statusCode: 200,
            data: _weatherPayload(
              temp: 16.5,
              fetchedAt: '2026-10-28T05:00:00Z',
            ),
          );
        },
      );

      final gpsLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.always,
        getCurrentPosition: () async => _makePosition(35.1796, 129.0756),
      );

      var currentClock = DateTime.utc(2026, 10, 28, 5, 10, 0);
      final notifier = WeatherNotifier(
        api: fakeApi,
        location: gpsLoc,
        clock: () => currentClock,
        loadImmediately: false,
      );
      addTearDown(notifier.dispose);

      // Initial fetch succeeds
      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.success));
      expect(notifier.state.isStale, isFalse);
      expect(notifier.state.usableWeatherForNewOutfit(now: currentClock), isNotNull);

      // After 30 minutes (05:30:00Z), weather expires -> usableWeatherForNewOutfit returns null
      final expiredClock = DateTime.utc(2026, 10, 28, 5, 30, 0);
      expect(notifier.state.usableWeatherForNewOutfit(now: expiredClock), isNull);

      // Refresh fails -> keeps previous weather as stale, usableWeatherForNewOutfit returns null even within 30m
      shouldFail = true;
      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.stale));
      expect(notifier.state.isStale, isTrue);
      expect(notifier.state.currentWeather, isNotNull);
      expect(notifier.state.currentWeather!.temperature, equals(16.5));
      expect(
        notifier.state.currentWeather!.fetchedAt,
        equals(DateTime.utc(2026, 10, 28, 5, 0, 0)),
      );
      expect(notifier.state.errorMessage, isNotNull);
      expect(notifier.state.usableWeatherForNewOutfit(now: currentClock), isNull);
    });

    test('ignores out-of-order late responses during rapid refreshes or location switches', () async {
      final completer1 = Completer<Response>();
      final completer2 = Completer<Response>();
      var callIndex = 0;

      final fakeApi = _FakeWeatherApi(
        onGetWeather: (lat, lon) {
          callIndex++;
          return callIndex == 1 ? completer1.future : completer2.future;
        },
      );

      final gpsLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.whileInUse,
        getCurrentPosition: () async => _makePosition(37.5, 127.0),
      );

      final notifier = WeatherNotifier(
        api: fakeApi,
        location: gpsLoc,
        clock: () => DateTime.utc(2026, 10, 28, 5, 0, 0),
        loadImmediately: false,
      );
      addTearDown(notifier.dispose);

      // Start first request, then immediately start second request
      final req1 = notifier.fetchWeather(lat: 35.0, lon: 129.0);
      final req2 = notifier.fetchWeatherForSeoulDefault();

      // Second request completes first (Seoul 21.0℃)
      completer2.complete(
        Response(
          requestOptions: RequestOptions(path: '/weather/current'),
          statusCode: 200,
          data: _weatherPayload(temp: 21.0),
        ),
      );
      await req2;
      expect(notifier.state.currentWeather!.temperature, equals(21.0));
      expect(notifier.state.isUsingDefaultLocation, isTrue);

      // First request completes late (Busan 11.0℃) -> must be ignored
      completer1.complete(
        Response(
          requestOptions: RequestOptions(path: '/weather/current'),
          statusCode: 200,
          data: _weatherPayload(temp: 11.0),
        ),
      );
      await req1;
      expect(notifier.state.currentWeather!.temperature, equals(21.0));
      expect(notifier.state.isUsingDefaultLocation, isTrue);
    });
  });

  group('Step 4 & 5: Minimum UI Flows (HomeScreen, Closet Selection Modal, WeatherOutfitScreen)', () {
    late Directory tempDir;
    late DatabaseHelper helper;
    late LocalFileManager fileManager;
    late ClothesDao clothesDao;
    late OutfitDao outfitDao;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('week5_ui_flow_test_');
      helper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(tempDir.path, 'ui_test.db'),
      );
      await helper.database;
      final docDir = Directory(p.join(tempDir.path, 'documents'))
        ..createSync(recursive: true);
      fileManager = LocalFileManager.inDirectory(docDir);
      clothesDao = ClothesDao(dbHelper: helper, fileManager: fileManager);
      outfitDao = OutfitDao(
        dbHelper: helper,
        clock: () => DateTime(2026, 10, 28, 14, 0, 0),
      );
    });

    tearDown(() async {
      await helper.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('HomeScreen displays default location badge, fetched time, and stale data warning', (tester) async {
      bool failNext = false;
      final fakeApi = _FakeWeatherApi(
        onGetWeather: (lat, lon) async {
          if (failNext) {
            throw DioException(
              requestOptions: RequestOptions(path: '/weather/current'),
              type: DioExceptionType.connectionError,
            );
          }
          return Response(
            requestOptions: RequestOptions(path: '/weather/current'),
            statusCode: 200,
            data: _weatherPayload(
              temp: 18.2,
              feelsLike: 17.5,
              fetchedAt: '2026-10-28T05:00:00Z',
            ),
          );
        },
      );

      final deniedLoc = LocationService(
        isLocationServiceEnabled: () async => true,
        checkPermission: () async => LocationPermission.denied,
        requestPermission: () async => LocationPermission.denied,
      );

      final weatherNotifier = WeatherNotifier(
        api: fakeApi,
        location: deniedLoc,
        clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
        loadImmediately: false,
      );

      await weatherNotifier.fetchWeather();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            weatherProvider.overrideWith((_) => weatherNotifier),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Permission denied banner and "서울 기본 위치로 조회" button shown
      expect(find.textContaining('위치 권한이 거부되었습니다'), findsOneWidget);
      expect(find.text('서울 기본 위치로 조회'), findsOneWidget);

      // Tap "서울 기본 위치로 조회"
      await tester.tap(find.text('서울 기본 위치로 조회'));
      await tester.pumpAndSettle();

      expect(find.text('기본 위치(서울) 기준'), findsOneWidget);
      expect(find.textContaining('조회 시각:'), findsOneWidget);
      expect(find.textContaining('18.2°C'), findsOneWidget);
      expect(find.textContaining('체감 17.5°C'), findsOneWidget);

      // Trigger failed refresh -> displays stale warning while keeping 18.2°C
      failNext = true;
      await weatherNotifier.fetchWeatherForSeoulDefault();
      await tester.pumpAndSettle();

      expect(find.text('오래된 날씨 데이터 (갱신 실패)'), findsOneWidget);
      expect(find.textContaining('18.2°C'), findsOneWidget);
    });

    testWidgets('ClosetScreen multi-selects clothes, opens save modal, preserves input on blank name, and saves outfit', (tester) async {
      await tester.runAsync(() async {
        await clothesDao.insert(
          ClothesItem(
            clothesId: 0,
            imagePath: '',
            category: '상의',
            subCategory: '블루 셔츠',
            color: 'Blue',
            createdAt: DateTime.utc(2026, 10, 28),
          ),
        );
        await clothesDao.insert(
          ClothesItem(
            clothesId: 0,
            imagePath: '',
            category: '하의',
            subCategory: '네이비 슬랙스',
            color: 'Navy',
            createdAt: DateTime.utc(2026, 10, 28),
          ),
        );
      });

      final closetNotifier = ClosetNotifier(dao: clothesDao);
      final outfitNotifier = OutfitNotifier(dao: outfitDao);
      final fakeApi = _FakeWeatherApi(
        onGetWeather: (lat, lon) async => Response(
          requestOptions: RequestOptions(path: '/weather/current'),
          statusCode: 200,
          data: _weatherPayload(temp: 19.0),
        ),
      );
      final weatherNotifier = WeatherNotifier(
        api: fakeApi,
        location: LocationService(
          isLocationServiceEnabled: () async => true,
          checkPermission: () async => LocationPermission.always,
          getCurrentPosition: () async => _makePosition(37.5665, 126.9780),
        ),
        clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closetProvider.overrideWith((_) => closetNotifier),
            outfitProvider.overrideWith((_) => outfitNotifier),
            weatherProvider.overrideWith((_) => weatherNotifier),
          ],
          child: const MaterialApp(home: ClosetScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Enter outfit selection mode
      await tester.tap(find.byTooltip('코디 선택'));
      await tester.pumpAndSettle();

      // Select both clothes
      await tester.ensureVisible(find.text('블루 셔츠'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('블루 셔츠'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('네이비 슬랙스'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('네이비 슬랙스'));
      await tester.pumpAndSettle();

      expect(find.text('선택됨: 2벌'), findsOneWidget);

      // Open save modal
      await tester.tap(find.text('코디 저장 모달 열기'));
      await tester.pumpAndSettle();

      // Enter memo, then clear name to test validation preserves memo
      await tester.enterText(
        find.widgetWithText(TextField, '코디 메모'),
        '출근용 조합 메모',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '코디 이름'),
        '   ',
      );
      final saveBtn = find.widgetWithText(ElevatedButton, '코디 저장하기');
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Error message shown, modal still open, memo preserved
      expect(find.text('코디 이름을 입력해 주세요.'), findsOneWidget);
      expect(find.text('출근용 조합 메모'), findsOneWidget);

      // Enter valid name and save
      await tester.enterText(
        find.widgetWithText(TextField, '코디 이름'),
        '오늘의 출근 코디',
      );
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final savedOutfits = await outfitDao.getAllOutfits();
      expect(savedOutfits, hasLength(1));
      expect(savedOutfits.single.name, equals('오늘의 출근 코디'));
      expect(savedOutfits.single.description, equals('출근용 조합 메모'));
      expect(savedOutfits.single.items, hasLength(2));
      expect(savedOutfits.single.weather, isNotNull);
      expect(savedOutfits.single.weather!.temperature, equals(19.0));
    });

    testWidgets('WeatherOutfitScreen renders matching outfits, outfits without weather in general list, and deleted-clothes notice', (tester) async {
      await tester.runAsync(() async {
        final clothId = await clothesDao.insert(
          ClothesItem(
            clothesId: 0,
            imagePath: 'clothes/top.jpg',
            category: '상의',
            subCategory: '니트',
            createdAt: DateTime.utc(2026, 10, 28),
          ),
        );

        // 1. Outfit with weather whose cloth will be deleted
        await outfitDao.insertOutfit(
          name: '의류 삭제된 18도 코디',
          rating: 5,
          items: [OutfitItemInput(clothesId: clothId)],
          weather: OutfitWeatherInfo(
            temperature: 18.0,
            feelsLike: 17.5,
            weatherCondition: 'Clear',
          ),
        );

        // 2. Outfit without weather
        await outfitDao.insertOutfit(
          name: '날씨 미포함 코디',
          rating: 4,
          items: [OutfitItemInput(clothesId: clothId)],
          weather: null,
        );

        // Delete the cloth so both outfits now have 0 remaining clothes
        await clothesDao.delete(clothId);
      });

      final outfitNotifier = OutfitNotifier(dao: outfitDao);
      final weatherNotifier = WeatherNotifier(
        api: _FakeWeatherApi(
          onGetWeather: (lat, lon) async => Response(
            requestOptions: RequestOptions(path: '/weather/current'),
            statusCode: 200,
            data: _weatherPayload(temp: 18.5),
          ),
        ),
        location: LocationService(
          isLocationServiceEnabled: () async => true,
          checkPermission: () async => LocationPermission.always,
          getCurrentPosition: () async => _makePosition(37.5665, 126.9780),
        ),
        clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            outfitProvider.overrideWith((_) => outfitNotifier),
            weatherProvider.overrideWith((_) => weatherNotifier),
          ],
          child: const MaterialApp(home: WeatherOutfitScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // In "현재 날씨" (18.5℃ ±3.5℃) tab: shows '의류 삭제된 18도 코디' and its deleted-clothes notice, excludes '날씨 미포함 코디'
      expect(find.text('의류 삭제된 18도 코디'), findsOneWidget);
      expect(find.text('구성 의류가 옷장에서 삭제되었습니다.'), findsOneWidget);
      expect(find.text('날씨 미포함 코디'), findsNothing);

      // Switch to "전체 코디" tab -> shows both outfits including '날씨 미포함 코디'
      await tester.tap(find.text('전체 코디'));
      await tester.pumpAndSettle();

      expect(find.text('의류 삭제된 18도 코디'), findsOneWidget);
      expect(find.text('날씨 미포함 코디'), findsOneWidget);
      expect(find.text('날씨 기록 없음'), findsOneWidget);
    });
  });
}
