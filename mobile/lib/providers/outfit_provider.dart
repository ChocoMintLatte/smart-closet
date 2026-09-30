import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/network/api_service.dart';
import '../models/outfit.dart';

class OutfitState {
  final List<Outfit> outfits;
  final List<Outfit> weatherMatchingOutfits;
  final bool isLoading;
  final String? errorMessage;

  OutfitState({
    this.outfits = const [],
    this.weatherMatchingOutfits = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  OutfitState copyWith({
    List<Outfit>? outfits,
    List<Outfit>? weatherMatchingOutfits,
    bool? isLoading,
    String? errorMessage,
  }) {
    return OutfitState(
      outfits: outfits ?? this.outfits,
      weatherMatchingOutfits: weatherMatchingOutfits ?? this.weatherMatchingOutfits,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

class OutfitNotifier extends StateNotifier<OutfitState> {
  OutfitNotifier() : super(OutfitState()) {
    fetchOutfits();
  }

  Future<void> fetchOutfits() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await apiService.getOutfits();
      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        final list = data.map((json) => Outfit.fromJson(json)).toList();
        state = state.copyWith(outfits: list, isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  Future<void> fetchMatchingOutfits(double temperature) async {
    try {
      final response = await apiService.getMatchingOutfits(temperature: temperature);
      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        final list = data.map((json) => Outfit.fromJson(json)).toList();
        state = state.copyWith(weatherMatchingOutfits: list);
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<bool> saveOutfit({
    required String name,
    String? description,
    required List<Map<String, dynamic>> items,
    Map<String, dynamic>? weather,
  }) async {
    try {
      final response = await apiService.createOutfit({
        "name": name,
        "description": description,
        "items": items,
        "weather": weather,
      });
      if (response.statusCode == 200) {
        await fetchOutfits();
        return true;
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
    return false;
  }
}

final outfitProvider = StateNotifierProvider<OutfitNotifier, OutfitState>((ref) {
  return OutfitNotifier();
});
