import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/database/clothes_dao.dart' as cd;
import '../core/database/outfit_dao.dart' as od;
import '../models/outfit.dart';
import '../models/recommendation_result.dart';
import '../services/recommendation/recommendation_engine.dart';
import '../services/recommendation/temperature_suitability.dart';
import 'closet_provider.dart';
import 'outfit_provider.dart';
import 'weather_provider.dart';

const _unchanged = Object();

class RecommendationState {
  final TodayRecommendationResult? todayResult;
  final int? activePairingTargetId;
  final PairRecommendationResult? activePairingResult;
  final bool isLoading;
  final String? errorMessage;
  final double? manualTemperature;
  final bool isUsingManualTemperature;
  final int calculationVersion;

  const RecommendationState({
    this.todayResult,
    this.activePairingTargetId,
    this.activePairingResult,
    this.isLoading = false,
    this.errorMessage,
    this.manualTemperature,
    this.isUsingManualTemperature = false,
    this.calculationVersion = 0,
  });

  RecommendationState copyWith({
    TodayRecommendationResult? todayResult,
    Object? activePairingTargetId = _unchanged,
    Object? activePairingResult = _unchanged,
    bool? isLoading,
    Object? errorMessage = _unchanged,
    Object? manualTemperature = _unchanged,
    bool? isUsingManualTemperature,
    int? calculationVersion,
  }) {
    return RecommendationState(
      todayResult: todayResult ?? this.todayResult,
      activePairingTargetId: identical(activePairingTargetId, _unchanged)
          ? this.activePairingTargetId
          : activePairingTargetId as int?,
      activePairingResult: identical(activePairingResult, _unchanged)
          ? this.activePairingResult
          : activePairingResult as PairRecommendationResult?,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: identical(errorMessage, _unchanged)
          ? this.errorMessage
          : errorMessage as String?,
      manualTemperature: identical(manualTemperature, _unchanged)
          ? this.manualTemperature
          : manualTemperature as double?,
      isUsingManualTemperature:
          isUsingManualTemperature ?? this.isUsingManualTemperature,
      calculationVersion: calculationVersion ?? this.calculationVersion,
    );
  }
}

class RecommendationNotifier extends StateNotifier<RecommendationState> {
  final cd.ClothesDao _clothesDao;
  final od.OutfitDao _outfitDao;
  final RecommendationEngine _engine;
  final DateTime Function() _clock;

  WeatherState? _lastWeatherState;
  int _requestId = 0;
  int _pairRequestId = 0;
  Timer? _expiryTimer;

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final weather = _lastWeatherState?.currentWeather;
    if (weather == null ||
        state.isUsingManualTemperature ||
        _lastWeatherState!.isStale ||
        weather.isExpired(now: _clock())) {
      return;
    }
    final delay =
        weather.fetchedAt.add(const Duration(minutes: 30)).difference(_clock());
    _expiryTimer = Timer(delay + const Duration(milliseconds: 1), () {
      if (mounted) refreshRecommendations();
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  RecommendationNotifier({
    cd.ClothesDao? clothesDao,
    od.OutfitDao? outfitDao,
    RecommendationEngine? engine,
    DateTime Function()? clock,
    bool loadImmediately = false,
    WeatherState? initialWeatherState,
  })  : _clothesDao = clothesDao ?? cd.clothesDao,
        _outfitDao = outfitDao ?? od.outfitDao,
        _engine = engine ?? recommendationEngine,
        _clock = clock ?? DateTime.now,
        _lastWeatherState = initialWeatherState,
        super(const RecommendationState()) {
    if (loadImmediately) {
      refreshRecommendations(initialWeatherState);
    }
  }

  WeatherState? get lastWeatherState => _lastWeatherState;

  /// Resolves effective temperature and temperature source strictly according to contract:
  /// 1. Manual temperature if user explicitly entered one
  /// 2. Current weather (fresh or stale/expired)
  /// 3. None (neutral weather=50)
  (double?, TemperatureSource) resolveEffectiveTemperature({
    WeatherState? weatherState,
  }) {
    if (state.isUsingManualTemperature && state.manualTemperature != null) {
      return (state.manualTemperature, TemperatureSource.manualInput);
    }

    final weather = weatherState?.currentWeather;
    if (weather != null) {
      final isStaleOrExpired =
          weatherState!.isStale || weather.isExpired(now: _clock());
      if (isStaleOrExpired) {
        return (weather.temperature, TemperatureSource.staleWeather);
      }
      return (weather.temperature, TemperatureSource.freshWeather);
    }

    return (null, TemperatureSource.none);
  }

  /// Refreshes today's Top 3 recommendations using full unfiltered closet and OOTD history.
  /// Uses [_requestId] to ignore late responses from superseded async DB reads.
  Future<void> refreshRecommendations([WeatherState? weatherState]) async {
    if (weatherState != null) {
      _lastWeatherState = weatherState;
    }
    final effectiveWeather = weatherState ?? _lastWeatherState;
    final requestId = ++_requestId;
    ++_pairRequestId;
    _scheduleExpiry();

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final allClothes = await _clothesDao.getAll();
      if (!mounted || requestId != _requestId) return;

      final allOutfits = await _outfitDao.getAllOutfits();
      if (!mounted || requestId != _requestId) return;

      final (temp, source) = resolveEffectiveTemperature(
        weatherState: effectiveWeather,
      );

      final result = _engine.recommendToday(
        closetItems: allClothes,
        outfits: allOutfits,
        temperature: temp,
        temperatureSource: source,
        limit: 3,
      );

      if (!mounted || requestId != _requestId) return;

      int? updatedPairTargetId = state.activePairingTargetId;
      PairRecommendationResult? updatedPairResult = state.activePairingResult;
      if (updatedPairTargetId != null) {
        final pairRes = _engine.recommendPairs(
          targetClothesId: updatedPairTargetId,
          closetItems: allClothes,
          outfits: allOutfits,
          temperature: temp,
          temperatureSource: source,
          limit: 8,
        );
        if (pairRes.status == PairingStatus.targetNotFound) {
          updatedPairTargetId = null;
          updatedPairResult = null;
        } else {
          updatedPairResult = pairRes;
        }
      }

      state = state.copyWith(
        todayResult: result,
        activePairingTargetId: updatedPairTargetId,
        activePairingResult: updatedPairResult,
        isLoading: false,
        errorMessage: null,
        calculationVersion: state.calculationVersion + 1,
      );
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: '추천 코디를 계산하지 못했습니다. 다시 시도해 주세요.',
      );
    }
  }

  /// Sets manual temperature and immediately recalculates.
  Future<void> setManualTemperature(
    double temp, {
    WeatherState? weatherState,
  }) async {
    TemperatureSuitabilityService.validateFiniteTemperature(temp);
    if (temp < -50.0 || temp > 50.0) {
      throw ArgumentError.value(temp, 'temp', '기온은 -50°C에서 50°C 사이여야 합니다.');
    }
    state = state.copyWith(
      manualTemperature: temp,
      isUsingManualTemperature: true,
    );
    await refreshRecommendations(weatherState ?? _lastWeatherState);
  }

  /// Clears manual temperature mode and switches back to current weather (or none if unavailable).
  Future<void> useCurrentWeather({WeatherState? weatherState}) async {
    state = state.copyWith(
      manualTemperature: null,
      isUsingManualTemperature: false,
    );
    await refreshRecommendations(weatherState ?? _lastWeatherState);
  }

  /// Handles weather updates. If user has selected manual temperature,
  /// the weather update is retained in memory but does NOT overwrite manual temperature.
  void onWeatherChanged(WeatherState weatherState) {
    _lastWeatherState = weatherState;
    if (!state.isUsingManualTemperature) {
      refreshRecommendations(weatherState);
    }
  }

  /// Clears stored pairing recommendation state.
  void clearPairing() {
    ++_pairRequestId;
    state = state.copyWith(
      activePairingTargetId: null,
      activePairingResult: null,
    );
  }

  /// Queries 1:1 pair recommendations for [targetClothesId] using unfiltered closet and OOTD history.
  /// If target item is deleted/not found, clears any previous pairing result.
  Future<PairRecommendationResult> getPairRecommendations(
    int targetClothesId, {
    WeatherState? weatherState,
  }) async {
    final pairReqId = ++_pairRequestId;
    final dataVersion = _requestId;
    final effectiveWeather = weatherState ?? _lastWeatherState;
    final allClothes = await _clothesDao.getAll();
    final allOutfits = await _outfitDao.getAllOutfits();

    final (temp, source) = resolveEffectiveTemperature(
      weatherState: effectiveWeather,
    );

    final result = _engine.recommendPairs(
      targetClothesId: targetClothesId,
      closetItems: allClothes,
      outfits: allOutfits,
      temperature: temp,
      temperatureSource: source,
      limit: 8,
    );

    if (mounted && pairReqId == _pairRequestId && dataVersion == _requestId) {
      if (result.status == PairingStatus.targetNotFound) {
        state = state.copyWith(
          activePairingTargetId: null,
          activePairingResult: null,
        );
      } else {
        state = state.copyWith(
          activePairingTargetId: targetClothesId,
          activePairingResult: result,
        );
      }
    }

    return result;
  }
}

final clothesDaoProvider = Provider<cd.ClothesDao>((ref) => cd.clothesDao);
final outfitDaoProvider = Provider<od.OutfitDao>((ref) => od.outfitDao);

final recommendationProvider =
    StateNotifierProvider<RecommendationNotifier, RecommendationState>((ref) {
  final cDao = ref.watch(clothesDaoProvider);
  final oDao = ref.watch(outfitDaoProvider);
  final notifier = RecommendationNotifier(
    clothesDao: cDao,
    outfitDao: oDao,
    engine: recommendationEngine,
    clock: () => ref.read(weatherProvider.notifier).currentNow,
    loadImmediately: false,
    initialWeatherState: ref.read(weatherProvider),
  );
  final lifecycle = AppLifecycleListener(onResume: () {
    notifier.refreshRecommendations(ref.read(weatherProvider));
  });
  ref.onDispose(lifecycle.dispose);

  ref.listen<int>(
    closetProvider.select((s) => s.mutationVersion),
    (prev, next) {
      if (prev != next) {
        notifier.refreshRecommendations(ref.read(weatherProvider));
      }
    },
  );

  ref.listen<List<Outfit>>(
    outfitProvider.select((s) => s.outfits),
    (prev, next) {
      notifier.refreshRecommendations(ref.read(weatherProvider));
    },
  );

  ref.listen<WeatherState>(
    weatherProvider,
    (prev, next) {
      if (prev?.currentWeather != next.currentWeather ||
          prev?.status != next.status) {
        notifier.onWeatherChanged(next);
      }
    },
  );

  notifier.refreshRecommendations(ref.read(weatherProvider));

  return notifier;
});
