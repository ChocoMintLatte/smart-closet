import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/storage/local_file_manager.dart';
import '../models/clothes_item.dart';
import 'clothes_image_widget.dart';

class ClothCard extends StatelessWidget {
  static final Map<String, double> _aspectRatioCache = {};

  static void clearAspectRatioCache() => _aspectRatioCache.clear();

  final ClothesItem item;
  final VoidCallback? onTap;
  final bool isSelected;
  final bool selectionMode;
  final VoidCallback? onSelectToggle;
  final double? imageAspectRatio;
  final LocalFileManager? fileManager;

  const ClothCard({
    super.key,
    required this.item,
    this.onTap,
    this.isSelected = false,
    this.selectionMode = false,
    this.onSelectToggle,
    this.imageAspectRatio,
    this.fileManager,
  });

  /// Computes a natural aspect ratio (width / height) for variable-height masonry layout.
  /// Reads local PNG dimensions when available (>10x10px), falling back to category-specific ratios.
  static double aspectRatioForItem(
    ClothesItem item, {
    LocalFileManager? fileManager,
  }) {
    final path = item.displayImageUrl;
    if (path.isNotEmpty && !path.startsWith('http')) {
      try {
        final files = fileManager ?? LocalFileManager.instance;
        final file = files.resolveFileSync(path);
        if (file != null && file.existsSync()) {
          final stat = file.statSync();
          final cacheKey = '${file.path}:${stat.size}:${stat.modified.millisecondsSinceEpoch}';
          final cached = _aspectRatioCache[cacheKey];
          if (cached != null) return cached;

          if (stat.size >= 24) {
            final raf = file.openSync();
            try {
              final header = raf.readSync(24);
              if (header.length == 24 &&
                  header[0] == 0x89 &&
                  header[1] == 0x50 &&
                  header[2] == 0x4E &&
                  header[3] == 0x47) {
                final bd = ByteData.sublistView(header);
                final w = bd.getUint32(16, Endian.big);
                final h = bd.getUint32(20, Endian.big);
                if (w > 10 && h > 10) {
                  final computed = (w / h).clamp(0.68, 1.25);
                  if (_aspectRatioCache.length >= 256) {
                    _aspectRatioCache.remove(_aspectRatioCache.keys.first);
                  }
                  _aspectRatioCache[cacheKey] = computed;
                  return computed;
                }
              }
            } finally {
              raf.closeSync();
            }
          }
        }
      } catch (_) {
        // Fallback to category ratio
      }
    }

    switch (item.category) {
      case '원피스':
        return 0.72;
      case '아우터':
        return 0.78;
      case '하의':
        return 0.82;
      case '상의':
        return 0.92;
      case '신발':
        return 1.08;
      case '액세서리':
        return 1.15;
      default:
        return 0.88;
    }
  }

  Color? _resolveSwatchColor() {
    final hex = item.colorHex ?? AppColorTokens.findByTokenOrAlias(item.color)?.hex;
    if (hex == null) return null;
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length != 6) return null;
    final parsed = int.tryParse('FF$clean', radix: 16);
    return parsed != null ? Color(parsed) : null;
  }

  @override
  Widget build(BuildContext context) {
    final title = item.subCategory ?? item.category;
    final ratio = imageAspectRatio ?? aspectRatioForItem(item, fileManager: fileManager);
    final swatch = _resolveSwatchColor();

    return Semantics(
      button: onTap != null,
      selected: isSelected,
      label: '$title, 카테고리 ${item.category}, 색상 ${item.color ?? "미지정"}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppColors.accent : AppColors.cardBorder,
              width: isSelected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final imageContent = ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Container(
                      color: const Color(0xFFF1F5F9),
                      child: ClothesImageWidget(
                        imagePath: item.displayImageUrl,
                        fit: BoxFit.contain,
                        fileManager: fileManager,
                      ),
                    ),
                    if (selectionMode)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Semantics(
                          button: true,
                          selected: isSelected,
                          label: '$title 코디 선택',
                          child: GestureDetector(
                            key: ValueKey('cloth_card_select_${item.clothesId}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: onSelectToggle ?? onTap,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: CircleAvatar(
                                  radius: 14,
                                  backgroundColor: isSelected
                                      ? AppColors.accent
                                      : Colors.black45,
                                  child: Icon(
                                    isSelected ? Icons.check : Icons.add,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );

              return Column(
                mainAxisSize: constraints.hasBoundedHeight
                    ? MainAxisSize.max
                    : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (constraints.hasBoundedHeight)
                    Expanded(child: imageContent)
                  else
                    AspectRatio(
                      aspectRatio: ratio,
                      child: imageContent,
                    ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (swatch != null) ...[
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: swatch,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.black26,
                                          width: 0.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Flexible(
                                    child: Text(
                                      item.color ?? "미지정",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (item.season != null && item.season!.isNotEmpty)
                              Text(
                                item.season!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
