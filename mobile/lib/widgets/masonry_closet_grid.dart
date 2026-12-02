import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../core/storage/local_file_manager.dart';
import '../core/theme/app_theme.dart';
import '../models/clothes_item.dart';
import 'cloth_card.dart';

/// Variable-height Pinterest-style masonry grid for clothing items.
/// Preserves reading/selection order via [OrdinalSortKey] and stable item keys.
class MasonryClosetGrid extends StatelessWidget {
  final List<ClothesItem> items;
  final Set<int> selectedIds;
  final bool selectionMode;
  final ValueChanged<ClothesItem> onItemTap;
  final ValueChanged<ClothesItem>? onItemSelectToggle;
  final EdgeInsetsGeometry? padding;
  final double spacing;
  final LocalFileManager? fileManager;

  const MasonryClosetGrid({
    super.key,
    required this.items,
    required this.onItemTap,
    this.selectedIds = const <int>{},
    this.selectionMode = false,
    this.onItemSelectToggle,
    this.padding,
    this.spacing = 14.0,
    this.fileManager,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colCount = AppBreakpoints.closetColumnCount(constraints.maxWidth);
        final resolvedPadding = padding ??
            EdgeInsets.all(AppBreakpoints.horizontalPadding(constraints.maxWidth));

        final columnWidgets = List.generate(colCount, (_) => <Widget>[]);
        final columnHeights = List<double>.filled(colCount, 0.0);

        for (int i = 0; i < items.length; i++) {
          final item = items[i];
          final ratio = ClothCard.aspectRatioForItem(
            item,
            fileManager: fileManager,
          );
          // Shortest column first (leftmost column on tie)
          int targetCol = 0;
          for (int c = 1; c < colCount; c++) {
            if (columnHeights[c] < columnHeights[targetCol]) {
              targetCol = c;
            }
          }

          if (columnWidgets[targetCol].isNotEmpty) {
            columnWidgets[targetCol].add(SizedBox(height: spacing));
          }

          final isSelected = selectedIds.contains(item.clothesId);
          columnWidgets[targetCol].add(
            RepaintBoundary(
              child: Semantics(
                sortKey: OrdinalSortKey(i.toDouble()),
                child: KeyedSubtree(
                  key: ValueKey('closet_grid_item_${item.clothesId}'),
                  child: ClothCard(
                    item: item,
                    imageAspectRatio: ratio,
                    isSelected: isSelected,
                    selectionMode: selectionMode,
                    fileManager: fileManager,
                    onTap: () => onItemTap(item),
                    onSelectToggle: onItemSelectToggle != null
                        ? () => onItemSelectToggle!(item)
                        : () => onItemTap(item),
                  ),
                ),
              ),
            ),
          );

          // Relative estimated height = 1 / aspectRatio + footer weight
          columnHeights[targetCol] += (1.0 / ratio) + 0.35;
        }

        return SingleChildScrollView(
          key: const ValueKey('masonry_closet_scroll_view'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: resolvedPadding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int c = 0; c < colCount; c++) ...[
                if (c > 0) SizedBox(width: spacing),
                Expanded(
                  key: ValueKey('masonry_column_$c'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: columnWidgets[c],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
