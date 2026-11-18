import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/database/clothes_dao.dart';
import '../models/clothes_item.dart';
import 'outfit_provider.dart';

const _unchanged = Object();

class ClosetState {
  final List<ClothesItem> items;
  final bool isLoading;
  final String? selectedCategory;
  final String? selectedSeason;
  final String? selectedColor;
  final String? errorMessage;
  final int mutationVersion;

  ClosetState({
    this.items = const [],
    this.isLoading = false,
    this.selectedCategory,
    this.selectedSeason,
    this.selectedColor,
    this.errorMessage,
    this.mutationVersion = 0,
  });

  ClosetState copyWith({
    List<ClothesItem>? items,
    bool? isLoading,
    Object? selectedCategory = _unchanged,
    Object? selectedSeason = _unchanged,
    Object? selectedColor = _unchanged,
    String? errorMessage,
    int? mutationVersion,
  }) =>
      ClosetState(
        items: items ?? this.items,
        isLoading: isLoading ?? this.isLoading,
        selectedCategory: identical(selectedCategory, _unchanged)
            ? this.selectedCategory
            : selectedCategory as String?,
        selectedSeason: identical(selectedSeason, _unchanged)
            ? this.selectedSeason
            : selectedSeason as String?,
        selectedColor: identical(selectedColor, _unchanged)
            ? this.selectedColor
            : selectedColor as String?,
        errorMessage: errorMessage,
        mutationVersion: mutationVersion ?? this.mutationVersion,
      );
}

class ClosetNotifier extends StateNotifier<ClosetState> {
  final ClothesDao _dao;
  final FutureOr<void> Function()? _onClothesChanged;
  int _requestId = 0;

  ClosetNotifier({
    ClothesDao? dao,
    bool loadImmediately = true,
    FutureOr<void> Function()? onClothesChanged,
  })  : _dao = dao ?? clothesDao,
        _onClothesChanged = onClothesChanged,
        super(ClosetState()) {
    if (loadImmediately) fetchClothes();
  }

  /// Omitted filters are retained; explicit null clears an individual filter.
  Future<void> fetchClothes(
      {Object? category = _unchanged,
      Object? season = _unchanged,
      Object? color = _unchanged}) async {
    if (!mounted) return;
    final requestId = ++_requestId;
    state = state.copyWith(
        isLoading: true,
        selectedCategory: category,
        selectedSeason: season,
        selectedColor: color);
    try {
      final items = await _dao.getAll(
          category: state.selectedCategory,
          season: state.selectedSeason,
          color: state.selectedColor);
      if (mounted && requestId == _requestId) {
        state = state.copyWith(items: items, isLoading: false);
      }
    } catch (e) {
      if (mounted && requestId == _requestId) {
        state = state.copyWith(
            isLoading: false, errorMessage: '옷장을 불러오지 못했습니다. 다시 시도해 주세요.');
      }
    }
  }

  Future<void> clearFilters() =>
      fetchClothes(category: null, season: null, color: null);

  /// Returns the entire wardrobe without active UI filters (e.g. for OutfitCanvasScreen).
  Future<List<ClothesItem>> getAllUnfilteredClothes() => _dao.getAll();

  Future<bool> _mutate(Future<int> Function() action) async {
    try {
      final count = await action();
      if (count == 0) {
        if (mounted) {
          state =
              state.copyWith(errorMessage: '의류를 찾을 수 없습니다. 새로고침 후 다시 시도해 주세요.');
        }
        return false;
      }
      if (mounted) {
        state = state.copyWith(mutationVersion: state.mutationVersion + 1);
      }
      await fetchClothes();
      await _onClothesChanged?.call();
      return true;
    } on ImageCleanupException catch (e) {
      if (mounted) {
        state = state.copyWith(mutationVersion: state.mutationVersion + 1);
      }
      await fetchClothes();
      await _onClothesChanged?.call();
      if (mounted) state = state.copyWith(errorMessage: e.toString());
      return true;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(errorMessage: '의류 변경을 저장하지 못했습니다. 다시 시도해 주세요.');
      }
      return false;
    }
  }

  Future<bool> addClothesItem(ClothesItem item) =>
      _mutate(() => _dao.insert(item));
  Future<bool> updateClothes(ClothesItem item) =>
      _mutate(() => _dao.update(item));
  Future<bool> deleteClothes(int clothesId) =>
      _mutate(() => _dao.delete(clothesId));
  Future<bool> addClothes(Map<String, dynamic> data) =>
      addClothesItem(ClothesItem.fromMap(data));
}

final closetProvider = StateNotifierProvider<ClosetNotifier, ClosetState>(
  (ref) => ClosetNotifier(
    onClothesChanged: () =>
        ref.read(outfitProvider.notifier).refreshAfterClothesChanged(),
  ),
);
