import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../core/theme/app_theme.dart';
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

enum _LayerReorderAction { toBack, backward, forward, toFront }

class _CanvasEntry {
  final ClothesItem clothes;
  String layerRole;
  int zIndex;
  double posX;
  double posY;
  double scale;
  double rotation;

  _CanvasEntry({
    required this.clothes,
    required this.layerRole,
    required this.zIndex,
    required this.posX,
    required this.posY,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  OutfitItemInput toInput() {
    return OutfitItemInput(
      clothesId: clothes.clothesId,
      layerRole: layerRole,
      zIndex: zIndex,
      posX: posX,
      posY: posY,
      scale: scale,
      rotation: rotation,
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
  static const double _canvasHeight = 320.0;
  static const double _itemBoxSize = 96.0;
  static const double _minScale = 0.5;
  static const double _maxScale = 2.0;
  static const double _maxAbsRotation = 0.785;

  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  int _rating = 5;
  bool _saveWithoutWeather = false;
  bool _submitting = false;
  String? _errorMessage;

  final List<_CanvasEntry> _entries = [];
  int? _selectedClothesId;
  List<ClothesItem> _unfilteredCloset = const [];
  bool _loadingCloset = true;

  bool get _isEditing => widget.existingOutfit != null;

  _CanvasEntry? get _selectedEntry {
    if (_selectedClothesId == null) return null;
    for (final entry in _entries) {
      if (entry.clothes.clothesId == _selectedClothesId) return entry;
    }
    return null;
  }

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

    if (existing != null) {
      final seen = <int>{};
      for (int i = 0; i < existing.items.length; i++) {
        final outfitItem = existing.items[i];
        if (!seen.add(outfitItem.clothes.clothesId)) continue;
        final defaults = OutfitItemInput.defaultPlacementForCategory(
          outfitItem.clothes.category,
          index: i,
        );
        _entries.add(
          _CanvasEntry(
            clothes: outfitItem.clothes,
            layerRole: outfitItem.layerRole,
            zIndex: outfitItem.zIndex,
            posX: (outfitItem.posX ?? defaults.x).clamp(0.08, 0.92),
            posY: (outfitItem.posY ?? defaults.y).clamp(0.08, 0.92),
            scale: outfitItem.scale.clamp(_minScale, _maxScale),
            rotation:
                outfitItem.rotation.clamp(-_maxAbsRotation, _maxAbsRotation),
          ),
        );
      }
    } else {
      final seedClothes = widget.initialItems ?? const <ClothesItem>[];
      final seen = <int>{};
      for (int i = 0; i < seedClothes.length; i++) {
        final item = seedClothes[i];
        if (!seen.add(item.clothesId)) continue;
        final defaults = OutfitItemInput.defaultPlacementForCategory(
          item.category,
          index: i,
        );
        final z = _uniqueZIndexStartingAt(defaults.baseZ);
        _entries.add(
          _CanvasEntry(
            clothes: item,
            layerRole: defaults.role,
            zIndex: z,
            posX: defaults.x,
            posY: defaults.y,
          ),
        );
      }
    }

    if (_entries.isNotEmpty) {
      final sorted = _sortedEntries();
      _selectedClothesId = sorted.last.clothes.clothesId;
    }

    Future.microtask(_loadUnfilteredCloset);
  }

  int _uniqueZIndexStartingAt(int baseZ) {
    var candidate = baseZ;
    while (_entries.any((e) => e.zIndex == candidate)) {
      candidate++;
    }
    return candidate;
  }

  List<_CanvasEntry> _sortedEntries() {
    final copy = List<_CanvasEntry>.from(_entries);
    copy.sort((a, b) {
      final cmp = a.zIndex.compareTo(b.zIndex);
      return cmp != 0
          ? cmp
          : a.clothes.clothesId.compareTo(b.clothes.clothesId);
    });
    return copy;
  }

  Future<void> _loadUnfilteredCloset() async {
    try {
      final all =
          await ref.read(closetProvider.notifier).getAllUnfilteredClothes();
      if (!mounted) return;
      setState(() {
        _unfilteredCloset = all;
        _loadingCloset = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _unfilteredCloset = ref.read(closetProvider).items;
        _loadingCloset = false;
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _addOrSelectItem(ClothesItem item) {
    final existingIdx =
        _entries.indexWhere((e) => e.clothes.clothesId == item.clothesId);
    if (existingIdx >= 0) {
      setState(() {
        _selectedClothesId = item.clothesId;
      });
      return;
    }
    final defaults = OutfitItemInput.defaultPlacementForCategory(
      item.category,
      index: _entries.length,
    );
    final z = _uniqueZIndexStartingAt(defaults.baseZ);
    setState(() {
      _entries.add(
        _CanvasEntry(
          clothes: item,
          layerRole: defaults.role,
          zIndex: z,
          posX: defaults.x,
          posY: defaults.y,
        ),
      );
      _selectedClothesId = item.clothesId;
    });
  }

  void _reorderLayer(_CanvasEntry target, _LayerReorderAction action) {
    final sorted = _sortedEntries();
    final idx = sorted.indexOf(target);
    if (idx < 0 || sorted.length <= 1) return;

    switch (action) {
      case _LayerReorderAction.toBack:
        if (idx == 0) return;
        sorted.removeAt(idx);
        sorted.insert(0, target);
        break;
      case _LayerReorderAction.backward:
        if (idx == 0) return;
        final prev = sorted[idx - 1];
        sorted[idx - 1] = target;
        sorted[idx] = prev;
        break;
      case _LayerReorderAction.forward:
        if (idx == sorted.length - 1) return;
        final next = sorted[idx + 1];
        sorted[idx + 1] = target;
        sorted[idx] = next;
        break;
      case _LayerReorderAction.toFront:
        if (idx == sorted.length - 1) return;
        sorted.removeAt(idx);
        sorted.add(target);
        break;
    }

    setState(() {
      for (int i = 0; i < sorted.length; i++) {
        sorted[i].zIndex = i * 10;
      }
    });
  }

  void _resetTransform(_CanvasEntry entry) {
    final idx = _entries.indexOf(entry);
    final defaults = OutfitItemInput.defaultPlacementForCategory(
      entry.clothes.category,
      index: idx >= 0 ? idx : 0,
    );
    setState(() {
      entry.posX = defaults.x;
      entry.posY = defaults.y;
      entry.scale = 1.0;
      entry.rotation = 0.0;
    });
  }

  void _removeEntry(_CanvasEntry entry) {
    setState(() {
      _entries
          .removeWhere((e) => e.clothes.clothesId == entry.clothes.clothesId);
      if (_selectedClothesId == entry.clothes.clothesId) {
        final remaining = _sortedEntries();
        _selectedClothesId =
            remaining.isNotEmpty ? remaining.last.clothes.clothesId : null;
      }
    });
  }

  Future<void> _openClosetPicker({String? category}) async {
    List<ClothesItem> allClothes;
    try {
      allClothes =
          await ref.read(closetProvider.notifier).getAllUnfilteredClothes();
      if (mounted) {
        setState(() {
          _unfilteredCloset = allClothes;
          _loadingCloset = false;
        });
      }
    } catch (_) {
      allClothes = _unfilteredCloset.isNotEmpty
          ? _unfilteredCloset
          : ref.read(closetProvider).items;
    }

    if (!mounted) return;
    final available = category == null
        ? allClothes
        : allClothes.where((item) => item.category == category).toList();
    final placedIds = _entries.map((e) => e.clothes.clothesId).toSet();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.65,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category == null ? "전체 옷장에서 의류 추가" : "$category 선택",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "총 ${available.length}벌",
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (available.isEmpty)
                    Expanded(
                      child: Center(
                        child: Text(
                          category == null
                              ? "옷장에 등록된 의류가 없습니다."
                              : "등록된 $category 아이템이 없습니다.",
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
                          childAspectRatio: 0.78,
                        ),
                        itemCount: available.length,
                        itemBuilder: (context, idx) {
                          final item = available[idx];
                          final isPlaced = placedIds.contains(item.clothesId);
                          return Semantics(
                            button: true,
                            label:
                                '${item.subCategory ?? item.category} (${item.category})${isPlaced ? " 배치됨" : " 추가"}',
                            child: InkWell(
                              key: ValueKey('picker_item_${item.clothesId}'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                _addOrSelectItem(item);
                                Navigator.pop(ctx);
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: isPlaced
                                        ? AppColors.accent
                                        : AppColors.cardBorder,
                                    width: isPlaced ? 1.5 : 1,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  color: const Color(0xFFF8FAFC),
                                ),
                                child: Column(
                                  children: [
                                    if (isPlaced)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent
                                              .withValues(alpha: 0.12),
                                          borderRadius:
                                              const BorderRadius.vertical(
                                            top: Radius.circular(9),
                                          ),
                                        ),
                                        child: const Text(
                                          '배치됨',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.accent,
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(4.0),
                                        child: ClothesImageWidget(
                                          imagePath: item.displayImageUrl,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        4,
                                        0,
                                        4,
                                        4,
                                      ),
                                      child: Text(
                                        item.subCategory ?? item.category,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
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
            ),
          ),
        );
      },
    );
  }

  List<OutfitItemInput> _collectSelectedInputs() {
    return _entries.map((e) => e.toInput()).toList();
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

  Widget _buildInteractiveCanvas() {
    final sorted = _sortedEntries();
    return Container(
      key: const ValueKey('outfit_interactive_canvas'),
      height: _canvasHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder, width: 1.5),
      ),
      child: _entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.layers_outlined,
                      size: 42,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '캔버스에 의류를 추가해 자유롭게 배치해 보세요',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _openClosetPicker(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('옷장에서 의류 추가'),
                    ),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 8,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Text(
                          '아이템 ${_entries.length}벌 • 드래그하여 자유 배치',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    for (final entry in sorted)
                      Builder(
                        builder: (context) {
                          final isSelected =
                              entry.clothes.clothesId == _selectedClothesId;
                          final maxLeft =
                              (width - _itemBoxSize).clamp(0.0, double.infinity);
                          final maxTop =
                              (height - _itemBoxSize).clamp(0.0, double.infinity);
                          final left = (entry.posX * width - _itemBoxSize / 2)
                              .clamp(0.0, maxLeft);
                          final top = (entry.posY * height - _itemBoxSize / 2)
                              .clamp(0.0, maxTop);
                          final title = entry.clothes.subCategory ??
                              entry.clothes.category;

                          return Positioned(
                            left: left,
                            top: top,
                            width: _itemBoxSize,
                            height: _itemBoxSize,
                            child: Semantics(
                              button: true,
                              selected: isSelected,
                              label:
                                  '$title 캔버스 아이템, 레이어 ${entry.zIndex}, 크기 ${(entry.scale * 100).round()}%',
                              child: GestureDetector(
                                key: ValueKey(
                                  'canvas_item_${entry.clothes.clothesId}',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  setState(() {
                                    _selectedClothesId =
                                        entry.clothes.clothesId;
                                  });
                                },
                                onPanStart: (_) {
                                  setState(() {
                                    _selectedClothesId =
                                        entry.clothes.clothesId;
                                  });
                                },
                                onPanUpdate: (details) {
                                  if (width <= 0 || height <= 0) return;
                                  setState(() {
                                    entry.posX = (entry.posX +
                                            details.delta.dx / width)
                                        .clamp(0.08, 0.92);
                                    entry.posY = (entry.posY +
                                            details.delta.dy / height)
                                        .clamp(0.08, 0.92);
                                  });
                                },
                                child: Transform.rotate(
                                  angle: entry.rotation,
                                  child: Transform.scale(
                                    scale: entry.scale,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isSelected
                                              ? AppColors.accent
                                              : AppColors.cardBorder,
                                          width: isSelected ? 2 : 1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.06),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Stack(
                                        children: [
                                          Column(
                                            children: [
                                              Expanded(
                                                child: ClothesImageWidget(
                                                  imagePath: entry
                                                      .clothes.displayImageUrl,
                                                  fit: BoxFit.contain,
                                                ),
                                              ),
                                              Text(
                                                title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (isSelected)
                                            Positioned(
                                              top: 0,
                                              left: 0,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.accent,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  'z:${entry.zIndex}',
                                                  style: const TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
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

  Widget _buildTransformControls(_CanvasEntry entry, bool isBusy) {
    final title = entry.clothes.subCategory ?? entry.clothes.category;
    return Container(
      key: const ValueKey('canvas_transform_controls'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$title (${entry.clothes.category})',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '레이어 순서 (z: ${entry.zIndex})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
              Text(
                '크기 ${(entry.scale * 100).round()}%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('layer_send_to_back_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () => _reorderLayer(entry, _LayerReorderAction.toBack),
                icon: const Icon(Icons.vertical_align_bottom, size: 16),
                label: const Text('맨 뒤로'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('layer_send_backward_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () => _reorderLayer(entry, _LayerReorderAction.backward),
                icon: const Icon(Icons.arrow_downward, size: 16),
                label: const Text('뒤로'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('layer_bring_forward_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () => _reorderLayer(entry, _LayerReorderAction.forward),
                icon: const Icon(Icons.arrow_upward, size: 16),
                label: const Text('앞으로'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('layer_bring_to_front_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () => _reorderLayer(entry, _LayerReorderAction.toFront),
                icon: const Icon(Icons.vertical_align_top, size: 16),
                label: const Text('맨 앞으로'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                key: const ValueKey('scale_down_button'),
                tooltip: '축소',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.zoom_out_rounded),
                onPressed: isBusy
                    ? null
                    : () {
                        setState(() {
                          entry.scale =
                              (entry.scale - 0.1).clamp(_minScale, _maxScale);
                        });
                      },
              ),
              Expanded(
                child: Semantics(
                  label: '선택 의류 크기 조절',
                  child: Slider(
                    key: const ValueKey('scale_slider'),
                    min: _minScale,
                    max: _maxScale,
                    divisions: 15,
                    value: entry.scale.clamp(_minScale, _maxScale),
                    onChanged: isBusy
                        ? null
                        : (v) {
                            setState(() {
                              entry.scale = v.clamp(_minScale, _maxScale);
                            });
                          },
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('scale_up_button'),
                tooltip: '확대',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.zoom_in_rounded),
                onPressed: isBusy
                    ? null
                    : () {
                        setState(() {
                          entry.scale =
                              (entry.scale + 0.1).clamp(_minScale, _maxScale);
                        });
                      },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('rotate_left_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () {
                        setState(() {
                          entry.rotation = (entry.rotation - 0.15)
                              .clamp(-_maxAbsRotation, _maxAbsRotation);
                        });
                      },
                icon: const Icon(Icons.rotate_left_rounded, size: 16),
                label: const Text('왼쪽 회전'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('rotate_right_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy
                    ? null
                    : () {
                        setState(() {
                          entry.rotation = (entry.rotation + 0.15)
                              .clamp(-_maxAbsRotation, _maxAbsRotation);
                        });
                      },
                icon: const Icon(Icons.rotate_right_rounded, size: 16),
                label: const Text('오른쪽 회전'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('reset_transform_button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: isBusy ? null : () => _resetTransform(entry),
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('위치 초기화'),
              ),
              TextButton.icon(
                key: const ValueKey('remove_canvas_item_button'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: const Color(0xFFDC2626),
                ),
                onPressed: isBusy ? null : () => _removeEntry(entry),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('캔버스에서 제거'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAddBar(bool isBusy) {
    const categories = ['아우터', '상의', '하의', '신발', '액세서리'];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          key: const ValueKey('open_closet_picker_button'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: isBusy ? null : () => _openClosetPicker(),
          icon: const Icon(Icons.checkroom_rounded, size: 18),
          label: Text(
            _loadingCloset
                ? '옷장에서 추가'
                : '옷장에서 추가 (${_unfilteredCloset.length})',
          ),
        ),
        for (final cat in categories)
          OutlinedButton.icon(
            key: ValueKey('quick_add_$cat'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: isBusy ? null : () => _openClosetPicker(category: cat),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text('$cat 추가'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ClosetState>(closetProvider, (previous, next) {
      if (previous != null &&
          previous.mutationVersion != next.mutationVersion) {
        _loadUnfilteredCloset();
      }
    });

    final weatherState = ref.watch(weatherProvider);
    final weatherNotifier = ref.read(weatherProvider.notifier);
    final outfitState = ref.watch(outfitProvider);
    final now = weatherNotifier.currentNow;
    final usableWeather = weatherState.usableWeatherForNewOutfit(now: now);
    final rawWeather = weatherState.currentWeather;
    final isExpired = rawWeather != null && rawWeather.isExpired(now: now);
    final isBusy = _submitting || outfitState.isSaving;
    final selectedEntry = _selectedEntry;
    final horizontalPad =
        AppBreakpoints.horizontalPadding(MediaQuery.of(context).size.width);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? "코디 수정" : "코디 조합 캔버스"),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 16),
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

            // Interactive Drag & Drop Layering Canvas
            _buildInteractiveCanvas(),
            const SizedBox(height: 12),

            // Quick Add Bar (Unfiltered Closet + Category shortcuts)
            _buildQuickAddBar(isBusy),

            if (selectedEntry != null) ...[
              const SizedBox(height: 14),
              _buildTransformControls(selectedEntry, isBusy),
            ],

            const SizedBox(height: 20),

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
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  "착용 만족도: ",
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                ...List.generate(5, (index) {
                  return IconButton(
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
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

            const SizedBox(height: 20),

            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(48, 48),
              ),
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
