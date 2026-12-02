import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../models/clothes_item.dart';
import '../models/recommendation_result.dart';
import '../providers/closet_provider.dart';
import '../providers/recommendation_provider.dart';
import '../widgets/clothes_image_widget.dart';
import '../widgets/color_palette_selector.dart';
import '../widgets/masonry_closet_grid.dart';
import '../widgets/tag_chip.dart';
import 'clothes_add_screen.dart';
import 'outfit_canvas_screen.dart';

class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({super.key});
  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  static const _categories = ['전체', '상의', '하의', '아우터', '신발', '액세서리', '원피스'];
  static const _seasons = ['전체', '봄', '여름', '가을', '겨울', '사계절'];
  final _colorController = TextEditingController();
  final _colorFocusNode = FocusNode();
  Timer? _searchTimer;

  bool _selectionMode = false;
  final Map<int, ClothesItem> _selectedItems = <int, ClothesItem>{};
  Set<int> get _selectedIds => _selectedItems.keys.toSet();

  @override
  void initState() {
    super.initState();
    _colorController.text = ref.read(closetProvider).selectedColor ?? '';
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _colorFocusNode.dispose();
    _colorController.dispose();
    super.dispose();
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      _selectedItems.clear();
    });
  }

  void _toggleSelectItem(ClothesItem item) {
    setState(() {
      if (_selectedItems.remove(item.clothesId) == null) {
        _selectedItems[item.clothesId] = item;
      }
    });
  }

  Future<void> _openSaveOutfitModal(List<ClothesItem> visibleItems) async {
    for (final item in visibleItems) {
      if (_selectedItems.containsKey(item.clothesId)) {
        _selectedItems[item.clothesId] = item;
      }
    }
    final selected = _selectedItems.values.toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('최소 1개 이상의 의류를 선택해 주세요.')),
      );
      return;
    }

    final saved = await showOutfitSaveModal(
      context,
      selectedClothes: selected,
    );
    if (!mounted) return;
    if (saved == true) {
      setState(() {
        _selectionMode = false;
        _selectedItems.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('선택한 의류로 코디를 저장했습니다.')),
      );
    }
  }

  Future<void> _delete(ClothesItem item) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('의류 삭제'),
              content: Text(
                  '${item.subCategory ?? item.category}을(를) 삭제하시겠습니까? 사진과 코디 연결도 함께 정리됩니다.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('취소')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('삭제'))
              ],
            ));
    if (confirmed != true || !mounted) return;
    final success =
        await ref.read(closetProvider.notifier).deleteClothes(item.clothesId);
    if (!mounted) return;
    if (success) {
      setState(() => _selectedItems.remove(item.clothesId));
    }
    final error = ref.read(closetProvider).errorMessage;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error ?? (success ? '의류와 사진을 삭제했습니다.' : '삭제하지 못했습니다.'))));
  }

  Future<void> _showItemDetail(ClothesItem item) async {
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
              SizedBox(
                  height: 200,
                  child: ClothesImageWidget(imagePath: item.displayImageUrl)),
              const SizedBox(height: 16),
              Text(item.subCategory ?? item.category,
                  style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                TagChip(label: item.category),
                for (final value in [
                  item.color,
                  item.season,
                  item.material,
                  item.pattern,
                  item.styleTags
                ])
                  if (value != null && value.isNotEmpty) TagChip(label: value),
              ]),
              const SizedBox(height: 16),
              FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'edit'),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('의류 정보 수정')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  key: const ValueKey('view_pairing_recommendations_button'),
                  onPressed: () => Navigator.pop(ctx, 'pair'),
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('페어링 추천 보기')),
              TextButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('의류 삭제')),
            ]),
      )),
    );
    if (!mounted) return;
    if (action == 'edit') {
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => ClothesAddScreen(item: item)));
    } else if (action == 'pair') {
      await _showPairingRecommendations(item);
    } else if (action == 'delete') {
      await _delete(item);
    }
  }

  Future<void> _showPairingRecommendations(ClothesItem item) async {
    final pairingNotifier = ref.read(recommendationProvider.notifier);
    try {
      await pairingNotifier.getPairRecommendations(item.clothesId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('페어링 추천을 불러오지 못했습니다. 다시 시도해 주세요.')));
      }
      return;
    }

    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Consumer(builder: (context, sheetRef, child) {
        final pairing = sheetRef.watch(recommendationProvider);
        final result = pairing.activePairingResult;
        if (result == null) {
          return const SafeArea(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('기준 의류가 삭제되었거나 추천이 종료되었습니다.')));
        }
        return SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            minChildSize: 0.4,
            maxChildSize: 0.9,
            builder: (sheetCtx, scrollController) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: ListView(
                controller: scrollController,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 50,
                        height: 50,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: ClothesImageWidget(
                            imagePath: item.displayImageUrl,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.subCategory ?? item.category,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '기준 의류 • ${item.category} • ${result.temperatureSource.badgeLabel}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  if (result.status != PairingStatus.ready) ...[
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            result.status == PairingStatus.targetNotFound
                                ? Icons.error_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 48,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            result.message,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '어울리는 페어링 추천 (${result.pairs.length}건)',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final pair in result.pairs)
                      Card(
                        key: ValueKey('pair_item_${pair.item.clothesId}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        elevation: 0.5,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: AppColors.cardBorder),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 60,
                                height: 60,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: ClothesImageWidget(
                                    imagePath: pair.item.displayImageUrl,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            pair.item.subCategory ??
                                                pair.item.category,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.success
                                                .withValues(alpha: 0.1),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            '${pair.score}점',
                                            style: const TextStyle(
                                              color: AppColors.success,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '기온 ${pair.breakdown.weatherContribution.round()}/40 · 색상 ${pair.breakdown.colorContribution.round()}/40 · 선호 ${pair.breakdown.userContribution.round()}/20',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      pair.reason,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    if (pair.missingInfo.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 4,
                                        children: pair.missingInfo
                                            .map(
                                              (info) => Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFFFFBEB),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  info,
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    color: Color(0xFFB45309),
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      }),
    );
    if (mounted) pairingNotifier.clearPairing();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(closetProvider);
    final notifier = ref.read(closetProvider.notifier);
    final filtered = state.selectedCategory != null ||
        state.selectedSeason != null ||
        (state.selectedColor?.isNotEmpty ?? false);

    // Keep color controller synced with state when external filter changes (chip/reset)
    if (!_colorFocusNode.hasFocus &&
        _colorController.text != (state.selectedColor ?? '') &&
        !(_searchTimer?.isActive ?? false)) {
      _colorController.text = state.selectedColor ?? '';
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
            _selectionMode ? '코디할 옷 선택 (${_selectedIds.length})' : '내 디지털 옷장'),
        actions: [
          IconButton(
            tooltip: _selectionMode ? '코디 선택 취소' : '코디 선택',
            icon: Icon(
              _selectionMode ? Icons.close_rounded : Icons.style_outlined,
            ),
            onPressed: _toggleSelectionMode,
          ),
          IconButton(
              tooltip: '필터 초기화',
              icon: const Icon(Icons.filter_alt_off_outlined),
              onPressed: () {
                _searchTimer?.cancel();
                _colorController.clear();
                notifier.clearFilters();
              }),
        ],
      ),
      body: Column(
        children: [
          // 1. Category Tabs (Horizontal Scroll)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: _categories.map((category) {
                final isSelected =
                    (state.selectedCategory ?? '전체') == category;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TagChip(
                    label: category,
                    isSelected: isSelected,
                    showCheckmark: isSelected && category != '전체',
                    onTap: () => notifier.fetchClothes(
                      category:
                          (category == '전체' || isSelected) ? null : category,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // 2. Season Filter Chips (Horizontal Scroll)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: _seasons.map((season) {
                final isSelected =
                    (state.selectedSeason ?? '전체') == season;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TagChip(
                    key: ValueKey('season_filter_chip_$season'),
                    label: season,
                    isSelected: isSelected,
                    showCheckmark: isSelected && season != '전체',
                    onTap: () => notifier.fetchClothes(
                      season: (season == '전체' || isSelected) ? null : season,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // 3. Color Palette Filter Chips (Horizontal Scroll)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ColorPaletteSelector(
              chipKeyPrefix: 'color_filter_chip_',
              selectedColor: state.selectedColor,
              allowDeselect: true,
              showAllChip: true,
              showHeader: false,
              isHorizontal: true,
              onSelected: (option) {
                _searchTimer?.cancel();
                final token = option?.token;
                _colorController.text = token ?? '';
                notifier.fetchClothes(color: token);
              },
            ),
          ),

          // 4. Free-text Color Search Field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _colorController,
              builder: (context, value, _) {
                return TextField(
                  controller: _colorController,
                  focusNode: _colorFocusNode,
                  decoration: InputDecoration(
                    labelText: '색상 검색',
                    hintText: '예: Navy, 차콜, 검정',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            tooltip: '색상 검색어 지우기',
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchTimer?.cancel();
                              _colorController.clear();
                              notifier.fetchClothes(color: null);
                            },
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                  ),
                  onChanged: (text) {
                    _searchTimer?.cancel();
                    _searchTimer =
                        Timer(const Duration(milliseconds: 250), () {
                      if (mounted) {
                        notifier.fetchClothes(
                          color: text.trim().isEmpty ? null : text.trim(),
                        );
                      }
                    });
                  },
                );
              },
            ),
          ),

          // 5. Filter Summary & Result Count Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text(
                  '총 ${state.items.length}벌',
                  key: const ValueKey('closet_result_count'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (state.selectedCategory != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TagChip(
                              key: const ValueKey('active_filter_category'),
                              label: '카테고리: ${state.selectedCategory} ✕',
                              isSelected: true,
                              onTap: () =>
                                  notifier.fetchClothes(category: null),
                            ),
                          ),
                        if (state.selectedSeason != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TagChip(
                              key: const ValueKey('active_filter_season'),
                              label: '계절: ${state.selectedSeason} ✕',
                              isSelected: true,
                              onTap: () =>
                                  notifier.fetchClothes(season: null),
                            ),
                          ),
                        if (state.selectedColor != null &&
                            state.selectedColor!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TagChip(
                              key: const ValueKey('active_filter_color'),
                              label:
                                  '색상: ${AppColorTokens.displayLabel(state.selectedColor!)} ✕',
                              isSelected: true,
                              onTap: () {
                                _searchTimer?.cancel();
                                _colorController.clear();
                                notifier.fetchClothes(color: null);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (filtered)
                  TextButton(
                    onPressed: () {
                      _searchTimer?.cancel();
                      _colorController.clear();
                      notifier.clearFilters();
                    },
                    child: const Text('필터 초기화',
                        style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),

          if (state.errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(child: Text(state.errorMessage!)),
                  TextButton(
                    onPressed: () => notifier.fetchClothes(),
                    child: const Text('다시 시도'),
                  )
                ],
              ),
            ),

          // 6. Clothing Items List / Masonry Grid
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () => notifier.fetchClothes(),
                    child: state.items.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              const SizedBox(height: 60),
                              Icon(
                                filtered
                                    ? Icons.filter_alt_off_outlined
                                    : Icons.checkroom_outlined,
                                size: 56,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                filtered
                                    ? '조건에 맞는 의류가 없습니다.'
                                    : '등록된 의류가 없습니다. 사진을 추가해 보세요.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Center(
                                child: filtered
                                    ? OutlinedButton.icon(
                                        icon: const Icon(Icons.refresh, size: 16),
                                        label: const Text('필터 초기화'),
                                        onPressed: () {
                                          _searchTimer?.cancel();
                                          _colorController.clear();
                                          notifier.clearFilters();
                                        },
                                      )
                                    : ElevatedButton.icon(
                                        icon: const Icon(
                                            Icons.add_a_photo_rounded,
                                            size: 16),
                                        label: const Text('옷 등록하기'),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  const ClothesAddScreen(),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          )
                        : MasonryClosetGrid(
                            items: state.items,
                            selectionMode: _selectionMode,
                            selectedIds: _selectedIds,
                            onItemTap: (item) => _selectionMode
                                ? _toggleSelectItem(item)
                                : _showItemDetail(item),
                            onItemSelectToggle: (item) =>
                                _toggleSelectItem(item),
                          ),
                  ),
          ),

          // 7. Outfit Selection Bottom Action Bar
          if (_selectionMode)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border:
                      Border(top: BorderSide(color: AppColors.cardBorder)),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '선택됨: ${_selectedIds.length}벌',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey(
                            'open_canvas_from_selection_button',
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _selectedIds.isEmpty
                              ? null
                              : () async {
                                  for (final item in state.items) {
                                    if (_selectedItems
                                        .containsKey(item.clothesId)) {
                                      _selectedItems[item.clothesId] = item;
                                    }
                                  }
                                  final saved = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => OutfitCanvasScreen(
                                        initialItems:
                                            _selectedItems.values.toList(),
                                      ),
                                    ),
                                  );
                                  if (!mounted) return;
                                  if (saved == true) {
                                    setState(() {
                                      _selectionMode = false;
                                      _selectedItems.clear();
                                    });
                                  }
                                },
                          icon: const Icon(Icons.layers_outlined, size: 18),
                          label: const Text('캔버스 열기'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _selectedIds.isEmpty
                              ? null
                              : () => _openSaveOutfitModal(state.items),
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: const Text('코디 저장 모달 열기'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
