import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';

/// Accessible 12-color palette selector with explicit Korean display names,
/// English storage tokens, color swatches, and >=48dp touch targets.
class ColorPaletteSelector extends StatelessWidget {
  final String? selectedColor;
  final String? selectedHex;
  final bool enabled;
  final bool allowDeselect;
  final bool showAllChip;
  final bool showHeader;
  final bool showEnglishToken;
  final String chipKeyPrefix;
  final bool isHorizontal;
  final void Function(ColorPaletteOption? option) onSelected;

  const ColorPaletteSelector({
    super.key,
    required this.selectedColor,
    required this.onSelected,
    this.selectedHex,
    this.enabled = true,
    this.allowDeselect = false,
    this.showAllChip = false,
    this.showHeader = true,
    this.showEnglishToken = true,
    this.chipKeyPrefix = 'chip_',
    this.isHorizontal = false,
  });

  bool _isOptionSelected(ColorPaletteOption option) {
    final current = selectedColor?.trim();
    if (current == null || current.isEmpty) return false;
    final matched = AppColorTokens.findByTokenOrAlias(current);
    if (matched != null) {
      return matched.token == option.token;
    }
    return current.toLowerCase() == option.token.toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final hasAnySelection =
        selectedColor != null && selectedColor!.trim().isNotEmpty;

    final chipWidgets = <Widget>[
      if (showAllChip)
        Semantics(
          button: true,
          selected: !hasAnySelection,
          label: '전체 색상 필터',
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: ChoiceChip(
              key: ValueKey('${chipKeyPrefix}All'),
              label: const Text(
                '전체 색상',
                style: TextStyle(fontSize: 12),
              ),
              selected: !hasAnySelection,
              onSelected: enabled ? (_) => onSelected(null) : null,
            ),
          ),
        ),
      for (final option in AppColorTokens.palette)
        Builder(
          builder: (context) {
            final isSelected = _isOptionSelected(option);
            return Semantics(
              button: true,
              selected: isSelected,
              label:
                  '${option.koreanLabel} (${option.token}) 색상 ${isSelected ? "선택됨" : "선택"}',
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: 48, minWidth: 48),
                child: ChoiceChip(
                  key: ValueKey('$chipKeyPrefix${option.token}'),
                  showCheckmark: true,
                  avatar: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: option.colorValue,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black26,
                        width: 0.8,
                      ),
                    ),
                  ),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        option.koreanLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (showEnglishToken) ...[
                        const SizedBox(width: 4),
                        Text(
                          option.token,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  selected: isSelected,
                  onSelected: !enabled
                      ? null
                      : (selected) {
                          if (selected) {
                            onSelected(option);
                          } else if (allowDeselect) {
                            onSelected(null);
                          }
                        },
                ),
              ),
            );
          },
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                '색상 팔레트 선택',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              if (selectedHex != null && selectedHex!.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Color(
                          int.parse(selectedHex!.replaceFirst('#', '0xFF')),
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.grey.shade400),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      selectedHex!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        if (isHorizontal)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < chipWidgets.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  chipWidgets[i],
                ],
              ],
            ),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: chipWidgets,
          ),
      ],
    );
  }
}
