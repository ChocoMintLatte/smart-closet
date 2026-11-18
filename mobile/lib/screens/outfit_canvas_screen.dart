import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../models/clothes_item.dart';
import '../models/outfit.dart';
import '../models/weather_data.dart';
import '../providers/closet_provider.dart';
import '../providers/outfit_provider.dart';
import '../providers/weather_provider.dart';
import '../widgets/clothes_image_widget.dart';

String _formatLocalTime(DateTime utcTime) {
  final local = utcTime.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

List<OutfitItemInput> buildOutfitInputsFromClothes(List<ClothesItem> clothes) {
  final inputs = <OutfitItemInput>[];
  final seen = <int>{};
  for (int i = 0; i < clothes.length; i++) {
    final item = clothes[i];
    if (!seen.add(item.clothesId)) continue;
    String role;
    int defaultZ;
    switch (item.category) {
      case '아우터':
        role = 'outer';
        defaultZ = 30;
        break;
      case '상의':
      case '원피스':
        role = 'top';
        defaultZ = 20;
        break;
      case '하의':
        role = 'bottom';
        defaultZ = 10;
        break;
      case '신발':
        role = 'shoes';
        defaultZ = 0;
        break;
      default:
        role = 'acc';
        defaultZ = 25;
    }
    inputs.add(
      OutfitItemInput(
        clothesId: item.clothesId,
        layerRole: role,
        zIndex: defaultZ + (clothes.length - i),
      ),
    );
  }
  return inputs;
}

/// Opens the OOTD save/edit modal sheet for selected clothes or an existing outfit.
Future<bool?> showOutfitSaveModal(
  BuildContext context, {
  required List<ClothesItem> selectedClothes,
  Outfit? existingOutfit,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(ctx).viewInsets.bottom,
      ),
      child: OutfitSaveModalSheet(
        selectedClothes: selectedClothes,
        existingOutfit: existingOutfit,
      ),
    ),
  );
}

class OutfitSaveModalSheet extends ConsumerStatefulWidget {
  final List<ClothesItem> selectedClothes;
  final Outfit? existingOutfit;

  const OutfitSaveModalSheet({
    super.key,
    required this.selectedClothes,
    this.existingOutfit,
  });

  @override
  ConsumerState<OutfitSaveModalSheet> createState() =>
      _OutfitSaveModalSheetState();
}

class _OutfitSaveModalSheetState extends ConsumerState<OutfitSaveModalSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late int _rating;
  bool _saveWithoutWeather = false;
  bool _submitting = false;
  String? _localError;

  bool get _isEditing => widget.existingOutfit != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingOutfit;
    _nameController = TextEditingController(
      text: existing?.name ?? "오늘의 코디",
    );
    _descController = TextEditingController(
      text: existing?.description ?? "",
    );
    _rating = existing?.rating ?? 5;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || ref.read(outfitProvider).isSaving) return;

    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _localError = '코디 이름을 입력해 주세요.';
      });
      return;
    }

    final inputs = buildOutfitInputsFromClothes(widget.selectedClothes);
    if (inputs.isEmpty) {
      setState(() {
        _localError = '최소 1개 이상의 의류를 선택해 주세요.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _localError = null;
    });

    try {
      final outfitNotifier = ref.read(outfitProvider.notifier);
      bool success;

      if (_isEditing) {
        success = await outfitNotifier.updateOutfit(
          outfitId: widget.existingOutfit!.outfitId,
          name: trimmedName,
          description: _descController.text.trim(),
          rating: _rating,
          items: inputs,
        );
      } else {
        final weatherNotifier = ref.read(weatherProvider.notifier);
        final weatherState = ref.read(weatherProvider);
        final now = weatherNotifier.currentNow;
        final usableWeather =
            weatherState.usableWeatherForNewOutfit(now: now);

        OutfitWeatherInfo? snapshot;
        if (!_saveWithoutWeather && usableWeather != null) {
          snapshot = OutfitWeatherInfo.fromWeatherData(
            usableWeather,
            now: now,
          );
        }

        success = await outfitNotifier.saveOutfitTyped(
          name: trimmedName,
          description: _descController.text.trim(),
          rating: _rating,
          items: inputs,
          weather: snapshot,
          now: now,
        );
      }

      if (!mounted) return;
      if (success) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _localError =
              ref.read(outfitProvider).errorMessage ?? '코디를 저장하지 못했습니다.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final weatherState = ref.watch(weatherProvider);
    final weatherNotifier = ref.read(weatherProvider.notifier);
    final outfitState = ref.watch(outfitProvider);
    final now = weatherNotifier.currentNow;
    final usableWeather = weatherState.usableWeatherForNewOutfit(now: now);
    final rawWeather = weatherState.currentWeather;
    final isExpired = rawWeather != null && rawWeather.isExpired(now: now);
    final isBusy = _submitting || outfitState.isSaving;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? '코디 정보 수정' : '코디 저장하기',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),

            // Selected clothes preview
            Text(
              '선택 의류 ${widget.selectedClothes.length}벌',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.selectedClothes.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final item = widget.selectedClothes[i];
                  return Container(
                    width: 72,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: ClothesImageWidget(
                            imagePath: item.displayImageUrl,
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.subCategory ?? item.category,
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
            const SizedBox(height: 14),

            // Weather section
            if (_isEditing)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Text(
                  widget.existingOutfit!.weather != null
                      ? '저장 당시 날씨 스냅샷 보존: ${widget.existingOutfit!.weather!.temperature.toStringAsFixed(1)}°C (${widget.existingOutfit!.weather!.weatherCondition})'
                      : '날씨 없이 저장된 코디입니다 (기존 스냅샷 상태 유지)',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: usableWeather != null && !_saveWithoutWeather
                      ? const Color(0xFFEFF6FF)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (usableWeather != null) ...[
                      Row(
                        children: [
                          const Icon(
                            Icons.wb_sunny_outlined,
                            size: 18,
                            color: AppColors.sunny,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '현재 날씨: ${usableWeather.temperature.toStringAsFixed(1)}°C / 체감 ${usableWeather.feelsLike.toStringAsFixed(1)}°C (${usableWeather.description})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '조회 시각: ${_formatLocalTime(usableWeather.fetchedAt)}${usableWeather.isDefaultLocation ? " • 기본 위치(서울)" : ""}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ] else ...[
                      Text(
                        rawWeather == null
                            ? '현재 날씨 정보가 없습니다. 날씨 없이 저장하거나 날씨를 조회해 주세요.'
                            : (isExpired
                                ? '날씨 조회 후 30분이 지나 만료되었습니다. 만료된 날씨는 자동 저장되지 않습니다.'
                                : '오래된 날씨 데이터(갱신 실패)는 자동 저장되지 않습니다.'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFB45309),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    Material(
                      color: Colors.transparent,
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _saveWithoutWeather || usableWeather == null,
                        onChanged: usableWeather == null
                            ? null
                            : (val) {
                                setState(() {
                                  _saveWithoutWeather = val ?? false;
                                });
                              },
                        title: const Text(
                          '날씨 없이 저장',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '코디 이름',
                hintText: '예: 가을 출근룩',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descController,
              decoration: const InputDecoration(
                labelText: '코디 메모',
                hintText: '착용감이나 스타일 메모',
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                const Text(
                  '착용 만족도: ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                ...List.generate(5, (index) {
                  return IconButton(
                    icon: Icon(
                      index < _rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: Colors.amber,
                    ),
                    onPressed: isBusy
                        ? null
                        : () => setState(() => _rating = index + 1),
                  );
                }),
              ],
            ),

            if (_localError != null) ...[
              const SizedBox(height: 8),
              Text(
                _localError!,
                style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],

            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: isBusy ? null : _submit,
              child: Text(
                isBusy
                    ? '저장 중...'
                    : (_isEditing ? '수정 완료' : '코디 저장하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OutfitCanvasScreen extends ConsumerStatefulWidget {
  final List<ClothesItem>? initialItems;
  final Outfit? existingOutfit;

  const OutfitCanvasScreen({
    super.key,
    this.initialItems,
    this.existingOutfit,
  });

  @override
  ConsumerState<OutfitCanvasScreen> createState() => _OutfitCanvasScreenState();
}

class _OutfitCanvasScreenState extends ConsumerState<OutfitCanvasScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  int _rating = 5;
  bool _saveWithoutWeather = false;
  bool _submitting = false;
  String? _errorMessage;

  ClothesItem? _outer;
  ClothesItem? _top;
  ClothesItem? _bottom;
  ClothesItem? _shoes;
  final List<ClothesItem> _extraItems = [];

  bool get _isEditing => widget.existingOutfit != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingOutfit;
    _nameController = TextEditingController(
      text: existing?.name ?? "오늘의 코디",
    );
    _descController = TextEditingController(
      text: existing?.description ?? "",
    );
    _rating = existing?.rating ?? 5;

    final seedClothes = existing != null
        ? existing.items.map((e) => e.clothes).toList()
        : (widget.initialItems ?? const <ClothesItem>[]);

    for (final item in seedClothes) {
      if (item.category == "아우터" && _outer == null) {
        _outer = item;
      } else if (item.category == "상의" && _top == null) {
        _top = item;
      } else if (item.category == "하의" && _bottom == null) {
        _bottom = item;
      } else if (item.category == "신발" && _shoes == null) {
        _shoes = item;
      } else {
        _extraItems.add(item);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _selectSlotItem(String slotCategory) {
    final closet = ref.read(closetProvider).items;
    final available =
        closet.where((item) => item.category == slotCategory).toList();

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
              Text(
                "$slotCategory 선택",
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              if (available.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Text(
                      "등록된 $slotCategory 아이템이 없습니다.",
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              else
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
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
                                child: ClothesImageWidget(
                                  imagePath: item.displayImageUrl,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: Text(
                                  item.subCategory ?? item.category,
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 11),
                                ),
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
          border: Border.all(
            color: item != null ? AppColors.accent : AppColors.cardBorder,
            width: item != null ? 1.5 : 1,
          ),
        ),
        child: item != null
            ? Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: ClothesImageWidget(
                        imagePath: item.displayImageUrl,
                        fit: BoxFit.contain,
                      ),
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
                  Text(
                    "$role 추가",
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  List<OutfitItemInput> _collectSelectedInputs() {
    final items = <OutfitItemInput>[];
    final seen = <int>{};

    void addIfUnique(int id, String role, int z) {
      if (seen.add(id)) {
        items.add(OutfitItemInput(clothesId: id, layerRole: role, zIndex: z));
      }
    }

    if (_outer != null) addIfUnique(_outer!.clothesId, 'outer', 3);
    if (_top != null) addIfUnique(_top!.clothesId, 'top', 2);
    if (_bottom != null) addIfUnique(_bottom!.clothesId, 'bottom', 1);
    if (_shoes != null) addIfUnique(_shoes!.clothesId, 'shoes', 0);
    for (int i = 0; i < _extraItems.length; i++) {
      addIfUnique(_extraItems[i].clothesId, 'acc', 4 + i);
    }
    return items;
  }

  Future<void> _save() async {
    if (_submitting || ref.read(outfitProvider).isSaving) return;

    final items = _collectSelectedInputs();
    if (items.isEmpty) {
      setState(() {
        _errorMessage = "최소 1개 이상의 의류를 선택해 주세요.";
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("최소 1개 이상의 의류를 선택해 주세요.")),
      );
      return;
    }

    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _errorMessage = "코디 이름을 입력해 주세요.";
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("코디 이름을 입력해 주세요.")),
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final outfitNotifier = ref.read(outfitProvider.notifier);
      bool success;

      if (_isEditing) {
        success = await outfitNotifier.updateOutfit(
          outfitId: widget.existingOutfit!.outfitId,
          name: trimmedName,
          description: _descController.text.trim(),
          rating: _rating,
          items: items,
        );
      } else {
        final weatherNotifier = ref.read(weatherProvider.notifier);
        final weatherState = ref.read(weatherProvider);
        final now = weatherNotifier.currentNow;
        final usableWeather =
            weatherState.usableWeatherForNewOutfit(now: now);

        OutfitWeatherInfo? snapshot;
        if (!_saveWithoutWeather && usableWeather != null) {
          snapshot = OutfitWeatherInfo.fromWeatherData(
            usableWeather,
            now: now,
          );
        }

        success = await outfitNotifier.saveOutfitTyped(
          name: trimmedName,
          description: _descController.text.trim(),
          rating: _rating,
          items: items,
          weather: snapshot,
          now: now,
        );
      }

      if (!mounted) return;
      if (success) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing
                  ? "코디 정보가 수정되었습니다!"
                  : (_saveWithoutWeather
                      ? "날씨 없이 코디가 로컬에 저장되었습니다!"
                      : "코디와 날씨 정보가 로컬에 저장되었습니다!"),
            ),
          ),
        );
      } else {
        final err =
            ref.read(outfitProvider).errorMessage ?? "코디를 저장하지 못했습니다.";
        setState(() {
          _errorMessage = err;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final weatherState = ref.watch(weatherProvider);
    final weatherNotifier = ref.read(weatherProvider.notifier);
    final outfitState = ref.watch(outfitProvider);
    final now = weatherNotifier.currentNow;
    final usableWeather = weatherState.usableWeatherForNewOutfit(now: now);
    final rawWeather = weatherState.currentWeather;
    final isExpired = rawWeather != null && rawWeather.isExpired(now: now);
    final isBusy = _submitting || outfitState.isSaving;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? "코디 수정" : "코디 조합 캔버스"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Current Weather Indicator & "Save without weather" option
            if (_isEditing)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Text(
                  widget.existingOutfit!.weather != null
                      ? "저장 당시 날씨 스냅샷 보존: ${widget.existingOutfit!.weather!.temperature.toStringAsFixed(1)}°C (${widget.existingOutfit!.weather!.weatherCondition})"
                      : "날씨 없이 저장된 코디입니다 (기존 스냅샷 상태 유지)",
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (usableWeather != null) ...[
                      Row(
                        children: [
                          const Icon(
                            Icons.wb_sunny_outlined,
                            size: 18,
                            color: AppColors.sunny,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "현재 날씨 연동: ${usableWeather.temperature.toStringAsFixed(1)}°C / 체감 ${usableWeather.feelsLike.toStringAsFixed(1)}°C (${usableWeather.description})",
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "조회 시각: ${_formatLocalTime(usableWeather.fetchedAt)}${usableWeather.isDefaultLocation ? ' • 기본 위치(서울)' : ''}",
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ] else ...[
                      Text(
                        rawWeather == null
                            ? "현재 날씨 정보가 없습니다. 날씨 없이 저장할 수 있습니다."
                            : (isExpired
                                ? "날씨 조회 후 30분이 지나 만료되었습니다. 만료된 날씨는 자동 저장되지 않습니다."
                                : "오래된 날씨 데이터(갱신 실패)는 자동 저장되지 않습니다."),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFB45309),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    Material(
                      color: Colors.transparent,
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _saveWithoutWeather || usableWeather == null,
                        onChanged: usableWeather == null
                            ? null
                            : (v) {
                                setState(() {
                                  _saveWithoutWeather = v ?? false;
                                });
                              },
                        title: const Text(
                          "날씨 없이 저장",
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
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

            if (_extraItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _extraItems.map((item) {
                  return Chip(
                    label: Text(item.subCategory ?? item.category),
                    onDeleted: () {
                      setState(() {
                        _extraItems.removeWhere(
                          (e) => e.clothesId == item.clothesId,
                        );
                      });
                    },
                  );
                }).toList(),
              ),
            ],

            const SizedBox(height: 24),

            // Outfit Info Form
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: "코디 이름",
                hintText: "예: 비 오는 날 깔끔 출근룩",
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              decoration: const InputDecoration(
                labelText: "코디 메모",
                hintText: "오늘 하루 착용감이나 스타일 메모",
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 16),

            // Rating
            Row(
              children: [
                const Text(
                  "착용 만족도: ",
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                ...List.generate(5, (index) {
                  return IconButton(
                    icon: Icon(
                      index < _rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: Colors.amber,
                    ),
                    onPressed: isBusy
                        ? null
                        : () => setState(() => _rating = index + 1),
                  );
                }),
              ],
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],

            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: isBusy ? null : _save,
              child: Text(
                isBusy
                    ? "저장 중..."
                    : (_isEditing ? "코디 수정 완료" : "코디 저장하기"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
