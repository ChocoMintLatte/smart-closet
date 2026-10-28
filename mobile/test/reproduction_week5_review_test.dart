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
import 'package:smart_closet/screens/weather_outfit_screen.dart';

class _StubWeatherApi extends ApiService {
  Future<Response> Function(double lat, double lon)? onGetWeather;

  _StubWeatherApi({this.onGetWeather});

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
}

Position _pos(double lat, double lon) {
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

Map<String, dynamic> _validWeatherJson({
  double temp = 20.0,
  double feelsLike = 19.5,
  String condition = 'Clear',
  String description = '맑음',
  int humidity = 48,
  double windSpeed = 2.1,
  String bracket = '20℃ ~ 22℃ (선선한 봄/가을)',
  List<String> categories = const ['긴팔 티셔츠', '가디건', '후드티', '면바지', '슬랙스'],
  String observedAt = '2026-10-28T05:00:00Z',
  String fetchedAt = '2026-10-28T05:00:00Z',
  String? cacheExpiresAt = '2026-10-28T05:30:00Z',
}) {
  return {
    'temperature': temp,
    'feels_like': feelsLike,
    'weather_condition': condition,
    'description': description,
    'humidity': humidity,
    'wind_speed': windSpeed,
    'temperature_bracket': bracket,
    'recommended_categories': categories,
    'observed_at': observedAt,
    'fetched_at': fetchedAt,
    if (cacheExpiresAt != null) 'cache_expires_at': cacheExpiresAt,
    'cached': false,
    'location_name': 'Seoul',
  };
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper helper;
  late LocalFileManager fileManager;
  late ClothesDao clothesDao;
  late OutfitDao outfitDao;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('week5_review_repro_');
    helper = DatabaseHelper.forDatabase(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(tempDir.path, 'repro.db'),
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

  group('[P1] WeatherOutfitScreen current weather synchronization & no arbitrary 20℃ fallback', () {
    testWidgets(
      'blocks arbitrary 20℃ search when weather is absent and re-queries when weather arrives or changes',
      (tester) async {
        await tester.runAsync(() async {
          final clothId = await clothesDao.insert(
            ClothesItem(
              clothesId: 0,
              imagePath: '',
              category: '상의',
              subCategory: '가을 셔츠',
              createdAt: DateTime.utc(2026, 10, 28),
            ),
          );

          await outfitDao.insertOutfit(
            name: '임의 20도 코디',
            rating: 5,
            items: [OutfitItemInput(clothesId: clothId)],
            weather: OutfitWeatherInfo(
              temperature: 20.0,
              feelsLike: 19.5,
              weatherCondition: 'Clear',
            ),
          );

          await outfitDao.insertOutfit(
            name: '8도 초겨울 코디',
            rating: 5,
            items: [OutfitItemInput(clothesId: clothId)],
            weather: OutfitWeatherInfo(
              temperature: 8.0,
              feelsLike: 6.5,
              weatherCondition: 'Clouds',
            ),
          );
        });

        double nextTemp = 20.0;
        final stubApi = _StubWeatherApi(
          onGetWeather: (lat, lon) async => Response(
            requestOptions: RequestOptions(path: '/weather/current'),
            statusCode: 200,
            data: _validWeatherJson(temp: nextTemp),
          ),
        );

        final outfitNotifier = OutfitNotifier(dao: outfitDao);
        // Start with no weather loaded yet (currentWeather == null)
        final weatherNotifier = WeatherNotifier(
          api: stubApi,
          location: LocationService(
            isLocationServiceEnabled: () async => true,
            checkPermission: () async => LocationPermission.always,
            getCurrentPosition: () async => _pos(37.5665, 126.9780),
          ),
          clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
          loadImmediately: false,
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

        // 1. When currentWeather is null, "현재 날씨" tab must NOT search 20.0℃
        expect(weatherNotifier.state.currentWeather, isNull);
        expect(outfitNotifier.state.targetTemperature, isNull);
        expect(find.text('임의 20도 코디'), findsNothing);
        expect(find.text('8도 초겨울 코디'), findsNothing);
        expect(
          find.textContaining('현재 날씨 정보가 없습니다'),
          findsOneWidget,
        );

        // 2. Weather arrives (20.0℃) -> WeatherOutfitScreen automatically queries 20.0 ± 3.5℃
        nextTemp = 20.0;
        await weatherNotifier.fetchWeather();
        await tester.pumpAndSettle();

        expect(outfitNotifier.state.targetTemperature, equals(20.0));
        expect(find.text('임의 20도 코디'), findsOneWidget);
        expect(find.text('8도 초겨울 코디'), findsNothing);

        // 3. Weather changes to 8.0℃ -> WeatherOutfitScreen automatically re-queries 8.0 ± 3.5℃
        nextTemp = 8.0;
        await weatherNotifier.fetchWeather();
        await tester.pumpAndSettle();

        expect(outfitNotifier.state.targetTemperature, equals(8.0));
        expect(find.text('임의 20도 코디'), findsNothing);
        expect(find.text('8도 초겨울 코디'), findsOneWidget);
      },
    );
  });

  group('[P2] Reject incomplete or timestamp-corrupted weather payloads', () {
    test('WeatherData.fromJson throws FormatException on missing fields or invalid timestamps', () {
      // 1. Temperature-only payload must fail
      expect(
        () => WeatherData.fromJson({
          'temperature': 18.5,
          'feels_like': 17.8,
        }),
        throwsFormatException,
      );

      // 2. Missing or blank weather_condition must fail (no 'Clear' fallback)
      final noCondition = _validWeatherJson()..remove('weather_condition');
      expect(() => WeatherData.fromJson(noCondition), throwsFormatException);

      final blankCondition = _validWeatherJson(condition: '   ');
      expect(() => WeatherData.fromJson(blankCondition), throwsFormatException);

      // 3. Missing or blank description must fail (no '맑음' fallback)
      final noDesc = _validWeatherJson()..remove('description');
      expect(() => WeatherData.fromJson(noDesc), throwsFormatException);

      final blankDesc = _validWeatherJson(description: '  ');
      expect(() => WeatherData.fromJson(blankDesc), throwsFormatException);

      // 4. Missing or out-of-range humidity must fail (no 50 fallback)
      final noHumidity = _validWeatherJson()..remove('humidity');
      expect(() => WeatherData.fromJson(noHumidity), throwsFormatException);

      final negativeHumidity = _validWeatherJson(humidity: -1);
      expect(() => WeatherData.fromJson(negativeHumidity), throwsFormatException);

      final overHumidity = _validWeatherJson(humidity: 101);
      expect(() => WeatherData.fromJson(overHumidity), throwsFormatException);

      // 5. Missing or negative wind_speed must fail (no 0.0 fallback)
      final noWind = _validWeatherJson()..remove('wind_speed');
      expect(() => WeatherData.fromJson(noWind), throwsFormatException);

      final negWind = _validWeatherJson(windSpeed: -0.5);
      expect(() => WeatherData.fromJson(negWind), throwsFormatException);

      // 6. Missing or blank temperature_bracket must fail
      final noBracket = _validWeatherJson()..remove('temperature_bracket');
      expect(() => WeatherData.fromJson(noBracket), throwsFormatException);

      final blankBracket = _validWeatherJson(bracket: ' ');
      expect(() => WeatherData.fromJson(blankBracket), throwsFormatException);

      // 7. Missing recommended_categories must fail
      final noCategories = _validWeatherJson()..remove('recommended_categories');
      expect(() => WeatherData.fromJson(noCategories), throwsFormatException);

      // 8. Missing or corrupted fetched_at / observed_at must fail (no DateTime.now() fallback)
      final noFetchedAt = _validWeatherJson()..remove('fetched_at');
      expect(() => WeatherData.fromJson(noFetchedAt), throwsFormatException);

      final badFetchedAt = _validWeatherJson(fetchedAt: 'not-a-timestamp');
      expect(() => WeatherData.fromJson(badFetchedAt), throwsFormatException);

      final noObservedAt = _validWeatherJson()..remove('observed_at');
      expect(() => WeatherData.fromJson(noObservedAt), throwsFormatException);

      final badObservedAt = _validWeatherJson(observedAt: 'invalid-date');
      expect(() => WeatherData.fromJson(badObservedAt), throwsFormatException);

      // 9. Corrupted non-null cache_expires_at must fail
      final badExpiresAt = _validWeatherJson(cacheExpiresAt: 'broken-date');
      expect(() => WeatherData.fromJson(badExpiresAt), throwsFormatException);
    });

    test('WeatherNotifier transitions to error/stale when response has missing fields or corrupted timestamps', () async {
      Map<String, dynamic> payloadToReturn = {
        'temperature': 21.0,
        'feels_like': 20.0,
        // Missing weather_condition, humidity, fetched_at, etc.
      };

      final stubApi = _StubWeatherApi(
        onGetWeather: (lat, lon) async => Response(
          requestOptions: RequestOptions(path: '/weather/current'),
          statusCode: 200,
          data: payloadToReturn,
        ),
      );

      final notifier = WeatherNotifier(
        api: stubApi,
        location: LocationService(
          isLocationServiceEnabled: () async => true,
          checkPermission: () async => LocationPermission.always,
          getCurrentPosition: () async => _pos(37.5665, 126.9780),
        ),
        clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
        loadImmediately: false,
      );
      addTearDown(notifier.dispose);

      await notifier.fetchWeather();
      expect(notifier.state.status, equals(WeatherLoadStatus.error));
      expect(notifier.state.currentWeather, isNull);
      expect(notifier.state.usableWeatherForNewOutfit(), isNull);
    });

    test('OutfitWeatherInfo.fromJson rejects missing temperature, feels_like, or weather_condition', () {
      expect(
        () => OutfitWeatherInfo.fromJson({'feels_like': 17.0, 'weather_condition': 'Clear'}),
        throwsFormatException,
      );
      expect(
        () => OutfitWeatherInfo.fromJson({'temperature': 18.0, 'weather_condition': 'Clear'}),
        throwsFormatException,
      );
      expect(
        () => OutfitWeatherInfo.fromJson({'temperature': 18.0, 'feels_like': 17.0}),
        throwsFormatException,
      );
      expect(
        () => OutfitWeatherInfo.fromJson({
          'temperature': 18.0,
          'feels_like': 17.0,
          'weather_condition': '   ',
        }),
        throwsFormatException,
      );
    });
  });

  group('[P2] Updating or deleting clothes refreshes outfit lists and IndexedStack screens', () {
    testWidgets(
      'editing or deleting clothes updates OutfitNotifier and WeatherOutfitScreen kept alive in IndexedStack',
      (tester) async {
        late int shirtId;
        await tester.runAsync(() async {
          shirtId = await clothesDao.insert(
            ClothesItem(
              clothesId: 0,
              imagePath: '',
              category: '상의',
              subCategory: '옥스포드 셔츠',
              color: 'Blue',
              createdAt: DateTime.utc(2026, 10, 28),
            ),
          );

          await outfitDao.insertOutfit(
            name: '출근 셔츠 코디',
            rating: 5,
            items: [OutfitItemInput(clothesId: shirtId)],
            weather: OutfitWeatherInfo(
              temperature: 18.0,
              feelsLike: 17.5,
              weatherCondition: 'Clear',
            ),
          );
        });

        final outfitNotifier = OutfitNotifier(dao: outfitDao);
        final closetNotifier = ClosetNotifier(
          dao: clothesDao,
          onClothesChanged: outfitNotifier.refreshAfterClothesChanged,
        );
        final weatherNotifier = WeatherNotifier(
          api: _StubWeatherApi(
            onGetWeather: (lat, lon) async => Response(
              requestOptions: RequestOptions(path: '/weather/current'),
              statusCode: 200,
              data: _validWeatherJson(temp: 18.0),
            ),
          ),
          location: LocationService(
            isLocationServiceEnabled: () async => true,
            checkPermission: () async => LocationPermission.always,
            getCurrentPosition: () async => _pos(37.5665, 126.9780),
          ),
          clock: () => DateTime.utc(2026, 10, 28, 5, 5, 0),
        );

        int tabIndex = 1; // Start on WeatherOutfitScreen to load initial state
        late StateSetter setTabState;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              closetProvider.overrideWith((_) => closetNotifier),
              outfitProvider.overrideWith((_) => outfitNotifier),
              weatherProvider.overrideWith((_) => weatherNotifier),
            ],
            child: MaterialApp(
              home: StatefulBuilder(
                builder: (ctx, setState) {
                  setTabState = setState;
                  return Scaffold(
                    body: IndexedStack(
                      index: tabIndex,
                      children: const [
                        ClosetScreen(),
                        WeatherOutfitScreen(),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially outfit has 1 clothing item ('옥스포드 셔츠') and no deleted-clothes notice
        expect(find.text('출근 셔츠 코디'), findsOneWidget);
        expect(find.text('구성 의류가 옷장에서 삭제되었습니다.'), findsNothing);
        expect(
          outfitNotifier.state.weatherMatchingOutfits.single.items.single.clothes.subCategory,
          equals('옥스포드 셔츠'),
        );

        // Switch to ClosetScreen tab (index 0) while WeatherOutfitScreen stays alive in IndexedStack
        setTabState(() => tabIndex = 0);
        await tester.pumpAndSettle();

        // 1. Update clothing item metadata via ClosetNotifier
        final existingShirt = closetNotifier.state.items.single;
        await tester.runAsync(() async {
          await closetNotifier.updateClothes(
            ClothesItem(
              clothesId: existingShirt.clothesId,
              imagePath: existingShirt.imagePath,
              category: existingShirt.category,
              subCategory: '리넨 셔츠',
              color: existingShirt.color,
              createdAt: existingShirt.createdAt,
            ),
          );
        });
        await tester.pumpAndSettle();

        // Verify both outfits list and weatherMatchingOutfits updated immediately
        expect(
          outfitNotifier.state.outfits.single.items.single.clothes.subCategory,
          equals('리넨 셔츠'),
        );
        expect(
          outfitNotifier.state.weatherMatchingOutfits.single.items.single.clothes.subCategory,
          equals('리넨 셔츠'),
        );

        // 2. Delete clothing item via ClosetNotifier
        await tester.runAsync(() async {
          await closetNotifier.deleteClothes(shirtId);
        });
        await tester.pumpAndSettle();

        // Switch back to WeatherOutfitScreen (index 1) in IndexedStack
        setTabState(() => tabIndex = 1);
        await tester.pumpAndSettle();

        // Verify WeatherOutfitScreen now displays the deleted-clothes notice instead of stale clothes
        expect(outfitNotifier.state.outfits.single.hasNoRemainingClothes, isTrue);
        expect(outfitNotifier.state.weatherMatchingOutfits.single.hasNoRemainingClothes, isTrue);
        expect(find.text('구성 의류가 옷장에서 삭제되었습니다.'), findsOneWidget);
      },
    );
  });
}
