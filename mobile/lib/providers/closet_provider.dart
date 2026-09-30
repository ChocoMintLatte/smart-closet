import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/network/api_service.dart';
import '../models/clothes_item.dart';

class ClosetState {
  final List<ClothesItem> items;
  final bool isLoading;
  final String? selectedCategory;
  final String? errorMessage;

  ClosetState({
    this.items = const [],
    this.isLoading = false,
    this.selectedCategory,
    this.errorMessage,
  });

  ClosetState copyWith({
    List<ClothesItem>? items,
    bool? isLoading,
    String? selectedCategory,
    String? errorMessage,
  }) {
    return ClosetState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      errorMessage: errorMessage,
    );
  }
}

class ClosetNotifier extends StateNotifier<ClosetState> {
  ClosetNotifier() : super(ClosetState()) {
    fetchClothes();
  }

  Future<void> fetchClothes({String? category}) async {
    state = state.copyWith(isLoading: true, errorMessage: null, selectedCategory: category);
    try {
      final response = await apiService.getClothes(category: category);
      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        final items = data.map((json) => ClothesItem.fromJson(json)).toList();
        state = state.copyWith(items: items, isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  Future<bool> addClothes(Map<String, dynamic> clothesData) async {
    try {
      final response = await apiService.createClothes(clothesData);
      if (response.statusCode == 200) {
        await fetchClothes(category: state.selectedCategory);
        return true;
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
    return false;
  }
}

final closetProvider = StateNotifierProvider<ClosetNotifier, ClosetState>((ref) {
  return ClosetNotifier();
});
