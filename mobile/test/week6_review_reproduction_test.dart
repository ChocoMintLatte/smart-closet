import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/models/recommendation_result.dart';
import 'package:smart_closet/providers/recommendation_provider.dart';
import 'package:smart_closet/providers/weather_provider.dart';

import 'recommendation_provider_test.dart' as fixtures;

void main() {
  test(
      'review: delayed pairing must not restore clothes deleted by a newer refresh',
      () async {
    final dao = fixtures.ControlledDelayClothesDao();
    final notifier = RecommendationNotifier(
      clothesDao: dao,
      outfitDao: fixtures.InMemoryOutfitDao(),
    );
    addTearDown(notifier.dispose);
    final oldItems = [
      fixtures.makeItem(id: 1, category: '상의', subCategory: '셔츠'),
      fixtures.makeItem(id: 2, category: '하의', subCategory: '바지'),
    ];
    final pairing = notifier.getPairRecommendations(1);
    final refresh = notifier.refreshRecommendations();
    dao.completers[1].complete([oldItems[1]]);
    await refresh;
    dao.completers[0].complete(oldItems);
    await pairing;
    expect(notifier.state.activePairingResult, isNull,
        reason: 'A newer closet refresh already removed the pairing target.');
  });

  testWidgets(
      'review: recommendation weather source expires without a data mutation',
      (tester) async {
    var now = DateTime.utc(2026, 11, 4, 3);
    final notifier = RecommendationNotifier(
      clothesDao: fixtures.InMemoryClothesDao(initialItems: [
        fixtures.makeItem(id: 1, category: '상의', subCategory: '셔츠'),
        fixtures.makeItem(id: 2, category: '하의', subCategory: '바지'),
      ]),
      outfitDao: fixtures.InMemoryOutfitDao(),
      clock: () => now,
    );
    addTearDown(notifier.dispose);
    await notifier.refreshRecommendations(WeatherState(
      status: WeatherLoadStatus.success,
      currentWeather:
          fixtures.createSampleWeather(temperature: 18, fetchedAt: now),
    ));
    expect(notifier.state.todayResult!.temperatureSource,
        TemperatureSource.freshWeather);
    now = now.add(const Duration(minutes: 31));
    await tester.pump(const Duration(minutes: 31));
    expect(notifier.state.todayResult!.temperatureSource,
        TemperatureSource.staleWeather);
  });
}
