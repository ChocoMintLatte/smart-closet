import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../models/outfit.dart';
import '../providers/closet_provider.dart';
import '../providers/outfit_provider.dart';
import '../providers/weather_provider.dart';
import '../services/recommendation/temperature_suitability.dart';
import '../widgets/clothes_image_widget.dart';
import '../widgets/tag_chip.dart';
import 'outfit_canvas_screen.dart';

class WeatherOutfitScreen extends ConsumerStatefulWidget {
  const WeatherOutfitScreen({super.key});

  @override
  ConsumerState<WeatherOutfitScreen> createState() =>
      _WeatherOutfitScreenState();
}

class _WeatherOutfitScreenState extends ConsumerState<WeatherOutfitScreen> {
  final List<Map<String, dynamic>> tempBrackets = [
    {"label": "전체 코디", "temp": null, "isAll": true},
    {"label": "현재 날씨", "temp": null, "isAll": false},
    {"label": "28℃+ 한여름", "temp": 29.0, "isAll": false},
    {"label": "23~27℃ 초여름", "temp": 25.0, "isAll": false},
    {"label": "20~22℃ 선선함", "temp": 21.0, "isAll": false},
    {"label": "17~19℃ 봄/가을", "temp": 18.0, "isAll": false},
    {"label": "12~16℃ 쌀쌀함", "temp": 14.0, "isAll": false},
    {"label": "9~11℃ 늦가을", "temp": 10.0, "isAll": false},
    {"label": "5~8℃ 초겨울", "temp": 7.0, "isAll": false},
    {"label": "4℃ 이하 한겨울", "temp": 0.0, "isAll": false},
  ];

  static const List<String> _conditionFilters = [
    '전체',
    'Clear',
    'Clouds',
    'Rain',
    'Snow',
  ];

  int selectedIndex = 1; // Default to "현재 날씨"
  String _selectedCondition = '전체';
  bool _useVirtualSlider = false;
  double _virtualTemp = 18.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(outfitProvider.notifier).fetchOutfits();
      _loadMatching();
    });
  }

  bool get _isShowingAll =>
      !_useVirtualSlider &&
      selectedIndex >= 0 &&
      selectedIndex < tempBrackets.length &&
      tempBrackets[selectedIndex]["isAll"] == true;

  bool get _isCurrentWeatherTab =>
      !_useVirtualSlider &&
      selectedIndex >= 0 &&
      selectedIndex < tempBrackets.length &&
      !_isShowingAll &&
      tempBrackets[selectedIndex]["temp"] == null;

  double? _currentTargetTemp() {
    if (_useVirtualSlider) {
      return _virtualTemp;
    }
    if (selectedIndex >= 0 &&
        selectedIndex < tempBrackets.length &&
        tempBrackets[selectedIndex]["temp"] != null) {
      return (tempBrackets[selectedIndex]["temp"] as num).toDouble();
    }
    final weather = ref.read(weatherProvider).currentWeather;
    if (weather != null) {
      return weather.temperature;
    }
    return null;
  }

  void _updateVirtualTemperature(double nextTemp) {
    final clamped = nextTemp.clamp(-15.0, 35.0).toDouble();
    setState(() {
      _useVirtualSlider = true;
      selectedIndex = -1;
      _virtualTemp = clamped;
    });
    _loadMatching();
  }

  void _loadMatching() {
    final conditionArg =
        _selectedCondition == '전체' ? null : _selectedCondition;
    if (_isShowingAll) {
      ref.read(outfitProvider.notifier).fetchOutfits();
      return;
    }
    final targetTemp = _currentTargetTemp();
    if (targetTemp == null) {
      ref
          .read(outfitProvider.notifier)
          .clearMatchingOutfits(weatherCondition: conditionArg);
      return;
    }
    ref.read(outfitProvider.notifier).fetchMatchingOutfits(
          targetTemp,
          weatherCondition: conditionArg,
        );
  }

  Future<void> _confirmDeleteOutfit(Outfit outfit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('코디 삭제'),
        content: Text(
          "'${outfit.name}' 코디 기록을 삭제하시겠습니까?\n(포함된 의류와 원본/누끼 사진은 삭제되지 않고 옷장에 그대로 보존됩니다.)",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok =
        await ref.read(outfitProvider.notifier).deleteOutfit(outfit.outfitId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '코디 기록을 삭제했습니다.' : '코디를 삭제하지 못했습니다.'),
      ),
    );
  }

  Future<void> _showOutfitDetail(Outfit outfit) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      outfit.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(
                      outfit.rating,
                      (_) => const Icon(
                        Icons.star_rounded,
                        size: 18,
                        color: Colors.amber,
                      ),
                    ),
                  ),
                ],
              ),
              if (outfit.description != null &&
                  outfit.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  outfit.description!,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: outfit.weather != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '당시 날씨: ${outfit.weather!.temperature.toStringAsFixed(1)}°C (체감 ${outfit.weather!.feelsLike.toStringAsFixed(1)}°C • ${outfit.weather!.weatherCondition})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          if (outfit.weather!.recordedDate != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '착용 일자: ${outfit.weather!.recordedDate}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ],
                      )
                    : const Text(
                        '날씨 없이 저장된 코디입니다.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              const Text(
                '구성 의류',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              if (outfit.hasNoRemainingClothes)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    '구성 의류가 옷장에서 삭제되었습니다.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                )
              else ...[
                _buildDetailCanvasPreview(outfit),
                const SizedBox(height: 12),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: outfit.items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final item = outfit.items[i];
                      return Container(
                        width: 86,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: ClothesImageWidget(
                                imagePath: item.clothes.displayImageUrl,
                                fit: BoxFit.contain,
                              ),
                            ),
                            Text(
                              item.clothes.subCategory ?? item.clothes.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.pop(ctx, 'edit'),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('코디 수정'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.pop(ctx, 'delete'),
                icon: const Icon(Icons.delete_outline),
                label: const Text('코디 삭제'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted) return;
    if (action == 'edit') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => OutfitCanvasScreen(existingOutfit: outfit),
        ),
      );
      if (mounted) _loadMatching();
    } else if (action == 'delete') {
      await _confirmDeleteOutfit(outfit);
    }
  }

  Widget _buildDetailCanvasPreview(Outfit outfit) {
    final sorted = List<OutfitItem>.from(outfit.items)
      ..sort((a, b) {
        final cmp = a.zIndex.compareTo(b.zIndex);
        return cmp != 0
            ? cmp
            : a.clothes.clothesId.compareTo(b.clothes.clothesId);
      });
    const double previewBoxSize = 64.0;
    return Container(
      key: const ValueKey('outfit_detail_canvas_preview'),
      height: 180,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final maxLeft = (w - previewBoxSize).clamp(0.0, double.infinity);
          final maxTop = (h - previewBoxSize).clamp(0.0, double.infinity);
          return Stack(
            children: [
              for (int i = 0; i < sorted.length; i++)
                Builder(
                  builder: (context) {
                    final item = sorted[i];
                    final defaults = OutfitItemInput.defaultPlacementForCategory(
                      item.clothes.category,
                      index: i,
                    );
                    final x = item.posX ?? defaults.x;
                    final y = item.posY ?? defaults.y;
                    final left =
                        (x * w - previewBoxSize / 2).clamp(0.0, maxLeft);
                    final top =
                        (y * h - previewBoxSize / 2).clamp(0.0, maxTop);
                    return Positioned(
                      left: left,
                      top: top,
                      width: previewBoxSize,
                      height: previewBoxSize,
                      child: Transform.rotate(
                        angle: item.rotation,
                        child: Transform.scale(
                          scale: item.scale,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.cardBorder),
                            ),
                            child: ClothesImageWidget(
                              imagePath: item.clothes.displayImageUrl,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildVirtualTempSliderCard(double horizontalPad) {
    final bracket =
        const TemperatureSuitabilityService().classifyBracket(_virtualTemp);
    final minRange = (_virtualTemp - 3.5).toStringAsFixed(1);
    final maxRange = (_virtualTemp + 3.5).toStringAsFixed(1);

    return Container(
      key: const ValueKey('virtual_temp_slider_card'),
      margin: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _useVirtualSlider ? const Color(0xFFEFF6FF) : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _useVirtualSlider ? AppColors.accent : AppColors.cardBorder,
          width: _useVirtualSlider ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                '가상 기온 슬라이더 탐색',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  bracket.label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _useVirtualSlider
                ? '가상 ${_virtualTemp.toStringAsFixed(1)}°C (±3.5°C: $minRange~$maxRange°C)'
                : '슬라이더를 움직여 기온별 코디 탐색',
            key: const ValueKey('virtual_temp_label'),
            style: TextStyle(
              fontSize: 12,
              fontWeight:
                  _useVirtualSlider ? FontWeight.w700 : FontWeight.w500,
              color: _useVirtualSlider
                  ? AppColors.accent
                  : AppColors.textSecondary,
            ),
          ),
          Row(
            children: [
              IconButton(
                key: const ValueKey('virtual_temp_minus_button'),
                tooltip: '기온 1도 낮추기',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _updateVirtualTemperature(_virtualTemp - 1.0),
              ),
              Expanded(
                child: Semantics(
                  label: '가상 기온 조절 슬라이더',
                  value: '${_virtualTemp.toStringAsFixed(1)}도',
                  child: Slider(
                    key: const ValueKey('virtual_temp_slider'),
                    min: -15.0,
                    max: 35.0,
                    divisions: 100,
                    label: '${_virtualTemp.toStringAsFixed(1)}°C',
                    value: _virtualTemp.clamp(-15.0, 35.0),
                    onChanged: _updateVirtualTemperature,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('virtual_temp_plus_button'),
                tooltip: '기온 1도 높이기',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _updateVirtualTemperature(_virtualTemp + 1.0),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<WeatherState>(weatherProvider, (previous, next) {
      final prevTemp = previous?.currentWeather?.temperature;
      final nextTemp = next.currentWeather?.temperature;
      final prevHasWeather = previous?.currentWeather != null;
      final nextHasWeather = next.currentWeather != null;
      if (_isCurrentWeatherTab &&
          (prevTemp != nextTemp || prevHasWeather != nextHasWeather)) {
        _loadMatching();
      }
    });

    ref.listen<ClosetState>(closetProvider, (previous, next) {
      if (previous != null &&
          previous.mutationVersion != next.mutationVersion) {
        ref.read(outfitProvider.notifier).refreshAfterClothesChanged();
      }
    });

    final outfitState = ref.watch(outfitProvider);
    final weather = ref.watch(weatherProvider).currentWeather;
    final horizontalPad =
        AppBreakpoints.horizontalPadding(MediaQuery.of(context).size.width);
    final displayList = _isShowingAll
        ? outfitState.outfits
        : outfitState.weatherMatchingOutfits;

    return Scaffold(
      appBar: AppBar(
        title: const Text("날씨 맞춤 코디 뷰어"),
        actions: [
          IconButton(
            tooltip: "새 코디 만들기",
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.add_rounded),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const OutfitCanvasScreen(),
                ),
              );
              if (mounted) _loadMatching();
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Current live temperature info
          if (weather != null)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 8),
              child: Text(
                "현재 위치 기온: ${weather.temperature.toStringAsFixed(1)}°C (${weather.description})${weather.isDefaultLocation ? ' • 기본 위치(서울)' : ''}",
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
            ),

          // Virtual Temperature Slider Card
          _buildVirtualTempSliderCard(horizontalPad),

          // Temperature Bracket Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 6),
            child: Row(
              children: List.generate(tempBrackets.length, (idx) {
                final isSelected = !_useVirtualSlider && selectedIndex == idx;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TagChip(
                    label: tempBrackets[idx]["label"],
                    isSelected: isSelected,
                    onTap: () {
                      setState(() {
                        _useVirtualSlider = false;
                        selectedIndex = idx;
                        final chipTemp = tempBrackets[idx]["temp"];
                        if (chipTemp != null) {
                          _virtualTemp =
                              (chipTemp as num).toDouble().clamp(-15.0, 35.0);
                        } else if (weather != null) {
                          _virtualTemp =
                              weather.temperature.clamp(-15.0, 35.0);
                        }
                      });
                      _loadMatching();
                    },
                  ),
                );
              }),
            ),
          ),

          // Weather condition filter chips (shown when filtering by temperature)
          if (!_isShowingAll)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 4),
              child: Row(
                children: [
                  const Text(
                    '날씨 상태: ',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  ..._conditionFilters.map((cond) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 48,
                          minWidth: 48,
                        ),
                        child: ChoiceChip(
                          label: Text(cond, style: const TextStyle(fontSize: 12)),
                          selected: _selectedCondition == cond,
                          onSelected: (_) {
                            setState(() => _selectedCondition = cond);
                            _loadMatching();
                          },
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // List of Outfits
          Expanded(
            child: displayList.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.wb_sunny_outlined,
                                    size: 54,
                                    color: AppColors.textMuted,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _isShowingAll
                                        ? "저장된 코디가 없습니다."
                                        : (_isCurrentWeatherTab &&
                                                weather == null
                                            ? "현재 날씨 정보가 없습니다. 날씨를 먼저 조회하거나 기온 구간을 선택해 주세요."
                                            : "해당 기온에 기록된 코디가 없습니다."),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    "코디를 생성할 때 날씨를 함께 저장해 두면\n비슷한 날씨(±3.5℃)에 자동으로 찾아볼 수 있습니다!",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  )
                : ListView.separated(
                    padding: EdgeInsets.all(horizontalPad),
                    itemCount: displayList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 16),
                    itemBuilder: (context, idx) {
                      final outfit = displayList[idx];
                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _showOutfitDetail(outfit),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        outfit.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    if (outfit.weather != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent
                                              .withValues(alpha: 0.1),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          "${outfit.weather!.temperature.toStringAsFixed(1)}°C • ${outfit.weather!.weatherCondition}",
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.accent,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      )
                                    else
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: const Text(
                                          "날씨 기록 없음",
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (outfit.description != null &&
                                    outfit.description!.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    outfit.description!,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                // Thumbnail row of clothes or empty notice if all clothes were deleted
                                if (outfit.hasNoRemainingClothes)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppColors.cardBorder,
                                      ),
                                    ),
                                    child: const Text(
                                      "구성 의류가 옷장에서 삭제되었습니다.",
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  )
                                else
                                  SizedBox(
                                    height: 80,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: outfit.items.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(width: 8),
                                      itemBuilder: (context, itemIdx) {
                                        final clothes =
                                            outfit.items[itemIdx].clothes;
                                        return Container(
                                          width: 80,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: AppColors.cardBorder,
                                            ),
                                          ),
                                          child: ClothesImageWidget(
                                            imagePath: clothes.displayImageUrl,
                                            fit: BoxFit.contain,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: List.generate(
                                        outfit.rating,
                                        (_) => const Icon(
                                          Icons.star_rounded,
                                          size: 16,
                                          color: Colors.amber,
                                        ),
                                      ),
                                    ),
                                    if (outfit.weather?.recordedDate != null)
                                      Flexible(
                                        child: Text(
                                          "기록: ${outfit.weather!.recordedDate}",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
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
