import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/database/outfit_dao.dart';
import '../models/outfit.dart';
import '../models/weather_data.dart';

const _unchanged = Object();

class OutfitState {
  final List<Outfit> outfits;
  final List<Outfit> weatherMatchingOutfits;
  final bool isLoading;
  final bool isMatchingLoading;
  final bool isSaving;
  final double? targetTemperature;
  final String? selectedWeatherCondition;
  final String? errorMessage;

  const OutfitState({
    this.outfits = const [],
    this.weatherMatchingOutfits = const [],
    this.isLoading = false,
    this.isMatchingLoading = false,
    this.isSaving = false,
    this.targetTemperature,
    this.selectedWeatherCondition,
    this.errorMessage,
  });

  OutfitState copyWith({
    List<Outfit>? outfits,
    List<Outfit>? weatherMatchingOutfits,
    bool? isLoading,
    bool? isMatchingLoading,
    bool? isSaving,
    Object? targetTemperature = _unchanged,
    Object? selectedWeatherCondition = _unchanged,
    Object? errorMessage = _unchanged,
  }) {
    return OutfitState(
      outfits: outfits ?? this.outfits,
      weatherMatchingOutfits:
          weatherMatchingOutfits ?? this.weatherMatchingOutfits,
      isLoading: isLoading ?? this.isLoading,
      isMatchingLoading: isMatchingLoading ?? this.isMatchingLoading,
      isSaving: isSaving ?? this.isSaving,
      targetTemperature: identical(targetTemperature, _unchanged)
          ? this.targetTemperature
          : targetTemperature as double?,
      selectedWeatherCondition: identical(selectedWeatherCondition, _unchanged)
          ? this.selectedWeatherCondition
          : selectedWeatherCondition as String?,
      errorMessage: identical(errorMessage, _unchanged)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

class OutfitNotifier extends StateNotifier<OutfitState> {
  final OutfitDao _dao;
  int _listRequestId = 0;
  int _matchingRequestId = 0;
  bool _savingLock = false;

  OutfitNotifier({
    OutfitDao? dao,
    bool loadImmediately = true,
  })  : _dao = dao ?? outfitDao,
        super(const OutfitState()) {
    if (loadImmediately) {
      fetchOutfits();
    }
  }

  /// Loads all saved outfits from local SQLite ordered by latest first.
  Future<void> fetchOutfits() async {
    if (!mounted) return;
    final requestId = ++_listRequestId;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final list = await _dao.getAllOutfits();
      if (mounted && requestId == _listRequestId) {
        state = state.copyWith(outfits: list, isLoading: false);
      }
    } catch (e) {
      if (mounted && requestId == _listRequestId) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: '코디 목록을 불러오지 못했습니다. 다시 시도해 주세요.',
        );
      }
    }
  }

  /// Queries past outfits within [temperature] ± [tolerance] (inclusive) from local SQLite.
  /// Outfits without weather snapshots are excluded here and shown in [outfits].
  /// Uses [_matchingRequestId] so rapid filter switches discard stale query results.
  Future<void> fetchMatchingOutfits(
    double temperature, {
    double tolerance = 3.5,
    Object? weatherCondition = _unchanged,
  }) async {
    if (!mounted) return;
    final requestId = ++_matchingRequestId;
    final effectiveCondition = identical(weatherCondition, _unchanged)
        ? state.selectedWeatherCondition
        : weatherCondition as String?;

    state = state.copyWith(
      isMatchingLoading: true,
      targetTemperature: temperature,
      selectedWeatherCondition: effectiveCondition,
      errorMessage: null,
    );

    try {
      final list = await _dao.getOutfitsByTemperature(
        temperature: temperature,
        tolerance: tolerance,
        weatherCondition: effectiveCondition,
      );
      if (mounted && requestId == _matchingRequestId) {
        state = state.copyWith(
          weatherMatchingOutfits: list,
          isMatchingLoading: false,
        );
      }
    } on OutfitValidationException catch (e) {
      if (mounted && requestId == _matchingRequestId) {
        state = state.copyWith(
          isMatchingLoading: false,
          errorMessage: e.message,
        );
      }
    } catch (e) {
      if (mounted && requestId == _matchingRequestId) {
        state = state.copyWith(
          isMatchingLoading: false,
          errorMessage: '날씨별 코디를 불러오지 못했습니다. 다시 시도해 주세요.',
        );
      }
    }
  }

  /// Clears temperature-based search results when no valid target temperature is available
  /// (e.g. "현재 날씨" tab selected before current weather has been fetched).
  void clearMatchingOutfits({Object? weatherCondition = _unchanged}) {
    if (!mounted) return;
    ++_matchingRequestId;
    final effectiveCondition = identical(weatherCondition, _unchanged)
        ? state.selectedWeatherCondition
        : weatherCondition as String?;
    state = state.copyWith(
      weatherMatchingOutfits: const [],
      isMatchingLoading: false,
      targetTemperature: null,
      selectedWeatherCondition: effectiveCondition,
      errorMessage: null,
    );
  }

  /// Refreshes both the full outfit list and active temperature search results
  /// after clothing items are updated or deleted in the closet.
  Future<void> refreshAfterClothesChanged() async {
    if (!mounted) return;
    await fetchOutfits();
    if (mounted && state.targetTemperature != null) {
      await fetchMatchingOutfits(state.targetTemperature!);
    }
  }

  Future<Outfit?> getOutfitById(int outfitId) {
    return _dao.getOutfitById(outfitId);
  }

  /// Saves a new outfit (and optional weather snapshot) to local SQLite.
  /// Prevents duplicate concurrent submissions via [_savingLock].
  Future<bool> saveOutfit({
    required String name,
    String? description,
    int rating = 5,
    required List<Map<String, dynamic>> items,
    Map<String, dynamic>? weather,
    DateTime? now,
  }) async {
    try {
      final parsedItems =
          items.map((m) => OutfitItemInput.fromMap(m)).toList();
      final parsedWeather =
          weather != null ? OutfitWeatherInfo.fromJson(weather) : null;
      return await saveOutfitTyped(
        name: name,
        description: description,
        rating: rating,
        items: parsedItems,
        weather: parsedWeather,
        now: now,
      );
    } on FormatException {
      if (mounted) {
        state = state.copyWith(
          isSaving: false,
          errorMessage: '코디 입력 형식이 올바르지 않습니다.',
        );
      }
      return false;
    }
  }

  Future<bool> saveOutfitTyped({
    required String name,
    String? description,
    int rating = 5,
    required List<OutfitItemInput> items,
    OutfitWeatherInfo? weather,
    DateTime? now,
  }) async {
    if (_savingLock) return false;
    _savingLock = true;
    if (mounted) {
      state = state.copyWith(isSaving: true, errorMessage: null);
    }

    try {
      await _dao.insertOutfit(
        name: name,
        description: description,
        rating: rating,
        items: items,
        weather: weather,
        now: now,
      );
      if (mounted) {
        state = state.copyWith(isSaving: false, errorMessage: null);
      }
      await fetchOutfits();
      if (mounted && state.targetTemperature != null) {
        await fetchMatchingOutfits(state.targetTemperature!);
      }
      return true;
    } on OutfitValidationException catch (e) {
      if (mounted) {
        state = state.copyWith(isSaving: false, errorMessage: e.message);
      }
      return false;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isSaving: false,
          errorMessage: '코디를 저장하지 못했습니다. 다시 시도해 주세요.',
        );
      }
      return false;
    } finally {
      _savingLock = false;
    }
  }

  /// Updates an existing outfit without overwriting its original weather snapshot.
  Future<bool> updateOutfit({
    required int outfitId,
    required String name,
    String? description,
    required int rating,
    List<OutfitItemInput>? items,
  }) async {
    if (_savingLock) return false;
    _savingLock = true;
    if (mounted) {
      state = state.copyWith(isSaving: true, errorMessage: null);
    }

    try {
      final updated = await _dao.updateOutfit(
        outfitId: outfitId,
        name: name,
        description: description,
        rating: rating,
        items: items,
      );
      if (updated == 0) {
        if (mounted) {
          state = state.copyWith(
            isSaving: false,
            errorMessage: '수정할 코디를 찾을 수 없습니다.',
          );
        }
        return false;
      }
      if (mounted) {
        state = state.copyWith(isSaving: false, errorMessage: null);
      }
      await fetchOutfits();
      if (mounted && state.targetTemperature != null) {
        await fetchMatchingOutfits(state.targetTemperature!);
      }
      return true;
    } on OutfitValidationException catch (e) {
      if (mounted) {
        state = state.copyWith(isSaving: false, errorMessage: e.message);
      }
      return false;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isSaving: false,
          errorMessage: '코디 수정 사항을 저장하지 못했습니다.',
        );
      }
      return false;
    } finally {
      _savingLock = false;
    }
  }

  /// Deletes an outfit from local SQLite while preserving clothing items and photos.
  Future<bool> deleteOutfit(int outfitId) async {
    try {
      final deleted = await _dao.deleteOutfit(outfitId);
      if (deleted == 0) {
        if (mounted) {
          state = state.copyWith(errorMessage: '삭제할 코디를 찾을 수 없습니다.');
        }
        return false;
      }
      await fetchOutfits();
      if (mounted && state.targetTemperature != null) {
        await fetchMatchingOutfits(state.targetTemperature!);
      }
      return true;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(errorMessage: '코디를 삭제하지 못했습니다. 다시 시도해 주세요.');
      }
      return false;
    }
  }
}

final outfitProvider =
    StateNotifierProvider<OutfitNotifier, OutfitState>((ref) {
  return OutfitNotifier();
});
