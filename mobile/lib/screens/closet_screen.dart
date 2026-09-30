import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../providers/closet_provider.dart';
import '../widgets/cloth_card.dart';
import '../widgets/tag_chip.dart';
import '../models/clothes_item.dart';
import '../core/network/api_service.dart';
import '../models/recommendation_result.dart';

class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  final List<String> categories = ["전체", "상의", "하의", "아우터", "신발", "액세서리"];
  String selectedCategory = "전체";

  void _showItemDetail(ClothesItem item) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        color: const Color(0xFFF1F5F9),
                        height: 220,
                        width: 220,
                        child: item.displayImageUrl.startsWith("http")
                            ? Image.network(item.displayImageUrl, fit: BoxFit.contain)
                            : const Icon(Icons.checkroom, size: 80, color: AppColors.textMuted),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    item.subCategory ?? item.category,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TagChip(label: "카테고리: ${item.category}"),
                      if (item.color != null) TagChip(label: "색상: ${item.color}"),
                      if (item.season != null) TagChip(label: "계절: ${item.season}"),
                      if (item.material != null) TagChip(label: "소재: ${item.material}"),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    "이 옷과 잘 어울리는 옷장 속 아이템 추천",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  FutureBuilder(
                    future: apiService.getPairRecommendations(item.clothesId),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (!snapshot.hasData || snapshot.data?.data == null) {
                        return const Text("어울리는 아이템을 불러올 수 없습니다.", style: TextStyle(color: AppColors.textMuted));
                      }
                      final res = snapshot.data!.data;
                      final List<dynamic> list = res['recommended_items'] ?? [];
                      if (list.isEmpty) {
                        return const Text("함께 매칭할 다른 카테고리의 옷을 더 등록해 보세요!", style: TextStyle(color: AppColors.textMuted));
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final pair = RecommendedPairItem.fromJson(list[idx]);
                          return ListTile(
                            tileColor: AppColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: AppColors.cardBorder),
                            ),
                            leading: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: pair.item.displayImageUrl.startsWith("http")
                                  ? Image.network(pair.item.displayImageUrl, fit: BoxFit.contain)
                                  : const Icon(Icons.checkroom, size: 24),
                            ),
                            title: Text(pair.item.subCategory ?? pair.item.category, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text("${pair.harmonyType} • ${pair.reason}", maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: Text("${pair.score}점", style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w700)),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final closetState = ref.watch(closetProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text("내 디지털 옷장"),
      ),
      body: Column(
        children: [
          // Category Tab Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: categories.map((cat) {
                final isSelected = selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TagChip(
                    label: cat,
                    isSelected: isSelected,
                    onTap: () {
                      setState(() {
                        selectedCategory = cat;
                      });
                      ref.read(closetProvider.notifier).fetchClothes(
                            category: cat == "전체" ? null : cat,
                          );
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const Divider(height: 1, color: AppColors.cardBorder),

          // Clothes Grid
          Expanded(
            child: closetState.isLoading
                ? const Center(child: CircularProgressIndicator())
                : closetState.items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.inventory_2_outlined, size: 64, color: AppColors.textMuted),
                            SizedBox(height: 12),
                            Text("등록된 의류가 없습니다.", style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
                            SizedBox(height: 4),
                            Text("+ 버튼을 눌러 새 옷을 촬영하고 등록해 보세요!", style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 14,
                          childAspectRatio: 0.75,
                        ),
                        itemCount: closetState.items.length,
                        itemBuilder: (context, index) {
                          final item = closetState.items[index];
                          return ClothCard(
                            item: item,
                            onTap: () => _showItemDetail(item),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
