import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../models/clothes_item.dart';
import '../providers/closet_provider.dart';
import '../providers/outfit_provider.dart';
import '../providers/weather_provider.dart';

class OutfitCanvasScreen extends ConsumerStatefulWidget {
  const OutfitCanvasScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<OutfitCanvasScreen> createState() => _OutfitCanvasScreenState();
}

class _OutfitCanvasScreenState extends ConsumerState<OutfitCanvasScreen> {
  final TextEditingController _nameController = TextEditingController(text: "오늘의 코디");
  final TextEditingController _descController = TextEditingController();
  int _rating = 5;

  ClothesItem? _outer;
  ClothesItem? _top;
  ClothesItem? _bottom;
  ClothesItem? _shoes;

  void _selectSlotItem(String slotCategory) {
    final closet = ref.read(closetProvider).items;
    final available = closet.where((item) => item.category == slotCategory).toList();

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("$slotCategory 선택", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (available.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Text("등록된 $slotCategory 아이템이 없습니다.", style: const TextStyle(color: AppColors.textMuted)),
                  ),
                )
              else
                Expanded(
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.8,
                    ),
                    itemCount: available.length,
                    itemBuilder: (context, idx) {
                      final item = available[idx];
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            if (slotCategory == "아우터") _outer = item;
                            if (slotCategory == "상의") _top = item;
                            if (slotCategory == "하의") _bottom = item;
                            if (slotCategory == "신발") _shoes = item;
                          });
                          Navigator.pop(context);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.cardBorder),
                            borderRadius: BorderRadius.circular(10),
                            color: const Color(0xFFF8FAFC),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: item.displayImageUrl.startsWith("http")
                                    ? Image.network(item.displayImageUrl, fit: BoxFit.contain)
                                    : const Icon(Icons.checkroom),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: Text(item.subCategory ?? item.category,
                                    maxLines: 1, style: const TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSlot(String role, ClothesItem? item) {
    return GestureDetector(
      onTap: () => _selectSlotItem(role),
      child: Container(
        height: 110,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: item != null ? AppColors.accent : AppColors.cardBorder, width: item != null ? 1.5 : 1),
        ),
        child: item != null
            ? Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: item.displayImageUrl.startsWith("http")
                          ? Image.network(item.displayImageUrl, fit: BoxFit.contain)
                          : const Icon(Icons.checkroom, size: 40),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          if (role == "아우터") _outer = null;
                          if (role == "상의") _top = null;
                          if (role == "하의") _bottom = null;
                          if (role == "신발") _shoes = null;
                        });
                      },
                      child: const CircleAvatar(
                        radius: 10,
                        backgroundColor: Colors.black45,
                        child: Icon(Icons.close, size: 12, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add, color: AppColors.textMuted, size: 24),
                  const SizedBox(height: 4),
                  Text("$role 추가", style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                ],
              ),
      ),
    );
  }

  Future<void> _save() async {
    List<Map<String, dynamic>> items = [];
    if (_outer != null) items.add({"clothes_id": _outer!.clothesId, "layer_role": "outer", "z_index": 3});
    if (_top != null) items.add({"clothes_id": _top!.clothesId, "layer_role": "top", "z_index": 2});
    if (_bottom != null) items.add({"clothes_id": _bottom!.clothesId, "layer_role": "bottom", "z_index": 1});
    if (_shoes != null) items.add({"clothes_id": _shoes!.clothesId, "layer_role": "shoes", "z_index": 0});

    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("최소 1개 이상의 의류를 선택해 주세요.")),
      );
      return;
    }

    // Auto-attach current weather
    final weatherState = ref.read(weatherProvider);
    Map<String, dynamic>? weatherMap;
    if (weatherState.currentWeather != null) {
      final w = weatherState.currentWeather!;
      weatherMap = {
        "temperature": w.temperature,
        "feels_like": w.feelsLike,
        "weather_condition": w.weatherCondition,
        "humidity": w.humidity,
        "wind_speed": w.windSpeed,
      };
    }

    final success = await ref.read(outfitProvider.notifier).saveOutfit(
      name: _nameController.text.trim().isEmpty ? "새 코디" : _nameController.text.trim(),
      description: _descController.text.trim(),
      items: items,
      weather: weatherMap,
    );

    if (success && mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("코디와 당시 날씨 정보가 함께 저장되었습니다!")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final weather = ref.watch(weatherProvider).currentWeather;

    return Scaffold(
      appBar: AppBar(
        title: const Text("코디 조합 캔버스"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Current Weather Indicator
            if (weather != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.wb_sunny_outlined, size: 18, color: AppColors.sunny),
                    const SizedBox(width: 8),
                    Text(
                      "현재 날씨 연동: ${weather.temperature.toStringAsFixed(1)}°C (${weather.description})",
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 16),

            // Canvas Grid (Outer, Top, Bottom, Shoes)
            Row(
              children: [
                Expanded(child: _buildSlot("아우터", _outer)),
                const SizedBox(width: 12),
                Expanded(child: _buildSlot("상의", _top)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _buildSlot("하의", _bottom)),
                const SizedBox(width: 12),
                Expanded(child: _buildSlot("신발", _shoes)),
              ],
            ),

            const SizedBox(height: 24),

            // Outfit Info Form
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: "코디 이름", hintText: "예: 비 오는 날 깔끔 출근룩"),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              decoration: const InputDecoration(labelText: "코디 메모", hintText: "오늘 하루 착용감이나 스타일 메모"),
              maxLines: 2,
            ),
            const SizedBox(height: 16),

            // Rating
            Row(
              children: [
                const Text("착용 만족도: ", style: TextStyle(fontWeight: FontWeight.w600)),
                ...List.generate(5, (index) {
                  return IconButton(
                    icon: Icon(
                      index < _rating ? Icons.star_rounded : Icons.star_border_rounded,
                      color: Colors.amber,
                    ),
                    onPressed: () => setState(() => _rating = index + 1),
                  );
                }),
              ],
            ),

            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: _save,
              child: const Text("코디 저장하기"),
            ),
          ],
        ),
      ),
    );
  }
}
