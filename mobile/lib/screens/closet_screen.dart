import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../models/clothes_item.dart';
import '../providers/closet_provider.dart';
import '../widgets/cloth_card.dart';
import '../widgets/clothes_image_widget.dart';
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
  Timer? _searchTimer;

  bool _selectionMode = false;
  final Set<int> _selectedIds = <int>{};

  @override
  void initState() {
    super.initState();
    _colorController.text = ref.read(closetProvider).selectedColor ?? '';
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _colorController.dispose();
    super.dispose();
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      _selectedIds.clear();
    });
  }

  void _toggleSelectItem(ClothesItem item) {
    setState(() {
      if (!_selectedIds.remove(item.clothesId)) {
        _selectedIds.add(item.clothesId);
      }
    });
  }

  Future<void> _openSaveOutfitModal(List<ClothesItem> allItems) async {
    final selected =
        allItems.where((i) => _selectedIds.contains(i.clothesId)).toList();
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
        _selectedIds.clear();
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
    } else if (action == 'delete') {
      await _delete(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(closetProvider);
    final notifier = ref.read(closetProvider.notifier);
    final filtered = state.selectedCategory != null ||
        state.selectedSeason != null ||
        (state.selectedColor?.isNotEmpty ?? false);
    return Scaffold(
      appBar: AppBar(
        title: Text(_selectionMode ? '코디할 옷 선택 (${_selectedIds.length})' : '내 디지털 옷장'),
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
      body: Column(children: [
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
                children: _categories
                    .map((category) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: TagChip(
                              label: category,
                              isSelected:
                                  (state.selectedCategory ?? '전체') == category,
                              onTap: () => notifier.fetchClothes(
                                  category:
                                      category == '전체' ? null : category)),
                        ))
                    .toList())),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              SizedBox(
                  width: 115,
                  child: DropdownButtonFormField<String>(
                      key: ValueKey(state.selectedSeason),
                      decoration: const InputDecoration(labelText: '계절'),
                      initialValue: state.selectedSeason ?? '전체',
                      items: _seasons
                          .map(
                              (s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (s) =>
                          notifier.fetchClothes(season: s == '전체' ? null : s))),
              const SizedBox(width: 12),
              Expanded(
                  child: TextField(
                      controller: _colorController,
                      decoration: const InputDecoration(
                          labelText: '색상 검색',
                          hintText: '예: Navy',
                          prefixIcon: Icon(Icons.search)),
                      onChanged: (value) {
                        _searchTimer?.cancel();
                        _searchTimer =
                            Timer(const Duration(milliseconds: 250), () {
                          if (mounted) {
                            notifier.fetchClothes(
                                color:
                                    value.trim().isEmpty ? null : value.trim());
                          }
                        });
                      })),
            ])),
        if (state.errorMessage != null)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(child: Text(state.errorMessage!)),
                TextButton(
                    onPressed: () => notifier.fetchClothes(),
                    child: const Text('다시 시도'))
              ])),
        Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () => notifier.fetchClothes(),
                    child: state.items.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                                const SizedBox(height: 80),
                                const Icon(Icons.checkroom_outlined, size: 56),
                                const SizedBox(height: 16),
                                Text(
                                    filtered
                                        ? '조건에 맞는 의류가 없습니다.'
                                        : '등록된 의류가 없습니다. 사진을 추가해 보세요.',
                                    textAlign: TextAlign.center),
                              ])
                        : GridView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    crossAxisSpacing: 14,
                                    mainAxisSpacing: 14,
                                    childAspectRatio: 0.75),
                            itemCount: state.items.length,
                            itemBuilder: (context, i) {
                              final item = state.items[i];
                              final isSelected =
                                  _selectedIds.contains(item.clothesId);
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: ClothCard(
                                      item: item,
                                      onTap: () => _selectionMode
                                          ? _toggleSelectItem(item)
                                          : _showItemDetail(item),
                                    ),
                                  ),
                                  if (_selectionMode)
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: GestureDetector(
                                        onTap: () => _toggleSelectItem(item),
                                        child: CircleAvatar(
                                          radius: 13,
                                          backgroundColor: isSelected
                                              ? AppColors.accent
                                              : Colors.black38,
                                          child: Icon(
                                            isSelected
                                                ? Icons.check
                                                : Icons.add,
                                            size: 16,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            }),
                  )),
        if (_selectionMode)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.cardBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '선택됨: ${_selectedIds.length}벌',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _selectedIds.isEmpty
                        ? null
                        : () => _openSaveOutfitModal(state.items),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('코디 저장 모달 열기'),
                  ),
                ],
              ),
            ),
          ),
      ]),
    );
  }
}
