import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../providers/outfit_provider.dart';
import '../providers/weather_provider.dart';
import '../widgets/tag_chip.dart';
import '../widgets/cloth_card.dart';

class WeatherOutfitScreen extends ConsumerStatefulWidget {
  const WeatherOutfitScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<WeatherOutfitScreen> createState() => _WeatherOutfitScreenState();
}

class _WeatherOutfitScreenState extends ConsumerState<WeatherOutfitScreen> {
  final List<Map<String, dynamic>> tempBrackets = [
    {"label": "현재 날씨", "temp": null},
    {"label": "28℃+ 한여름", "temp": 29.0},
    {"label": "23~27℃ 초여름", "temp": 25.0},
    {"label": "20~22℃ 선선함", "temp": 21.0},
    {"label": "17~19℃ 봄/가을", "temp": 18.0},
    {"label": "12~16℃ 쌀쌀함", "temp": 14.0},
    {"label": "9~11℃ 늦가을", "temp": 10.0},
    {"label": "5~8℃ 초겨울", "temp": 7.0},
    {"label": "4℃ 이하 한겨울", "temp": 0.0},
  ];

  int selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMatching();
    });
  }

  void _loadMatching() {
    final weather = ref.read(weatherProvider).currentWeather;
    double targetTemp = 20.0;

    if (tempBrackets[selectedIndex]["temp"] != null) {
      targetTemp = tempBrackets[selectedIndex]["temp"];
    } else if (weather != null) {
      targetTemp = weather.temperature;
    }

    ref.read(outfitProvider.notifier).fetchMatchingOutfits(targetTemp);
  }

  @override
  Widget build(BuildContext context) {
    final outfitState = ref.watch(outfitProvider);
    final weather = ref.watch(weatherProvider).currentWeather;
    final matchingList = outfitState.weatherMatchingOutfits;

    return Scaffold(
      appBar: AppBar(
        title: const Text("날씨 맞춤 코디 뷰어"),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Current live temperature info
          if (weather != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                "현재 위치 기온: ${weather.temperature.toStringAsFixed(1)}°C (${weather.description})",
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.accent),
              ),
            ),

          // Temperature Bracket Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: List.generate(tempBrackets.length, (idx) {
                final isSelected = selectedIndex == idx;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TagChip(
                    label: tempBrackets[idx]["label"],
                    isSelected: isSelected,
                    onTap: () {
                      setState(() => selectedIndex = idx);
                      _loadMatching();
                    },
                  ),
                );
              }),
            ),
          ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // List of Outfits
          Expanded(
            child: matchingList.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(Icons.wb_sunny_outlined, size: 54, color: AppColors.textMuted),
                          SizedBox(height: 12),
                          Text("해당 기온에 기록된 코디가 없습니다.", style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
                          SizedBox(height: 6),
                          Text("코디를 생성할 때 날씨를 함께 저장해 두면\n비슷한 날씨에 자동으로 찾아볼 수 있습니다!",
                              textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: matchingList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 16),
                    itemBuilder: (context, idx) {
                      final outfit = matchingList[idx];
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(outfit.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                  if (outfit.weather != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        "${outfit.weather!.temperature.toStringAsFixed(1)}°C • ${outfit.weather!.weatherCondition}",
                                        style: const TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                ],
                              ),
                              if (outfit.description != null && outfit.description!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(outfit.description!, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                              ],
                              const SizedBox(height: 12),
                              // Thumbnail row of clothes
                              SizedBox(
                                height: 80,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: outfit.items.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                                  itemBuilder: (context, itemIdx) {
                                    final clothes = outfit.items[itemIdx].clothes;
                                    return Container(
                                      width: 80,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: AppColors.cardBorder),
                                      ),
                                      child: clothes.displayImageUrl.startsWith("http")
                                          ? Image.network(clothes.displayImageUrl, fit: BoxFit.contain)
                                          : const Icon(Icons.checkroom),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  ...List.generate(outfit.rating, (_) => const Icon(Icons.star_rounded, size: 16, color: Colors.amber)),
                                  const Spacer(),
                                  if (outfit.weather?.recordedDate != null)
                                    Text("기록: ${outfit.weather!.recordedDate}", style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                ],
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
  }
}
