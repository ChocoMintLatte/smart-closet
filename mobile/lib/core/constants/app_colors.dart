import 'package:flutter/material.dart';

class AppColors {
  static const Color primary = Color(0xFF1E293B);      // Slate 800
  static const Color primaryLight = Color(0xFF334155); // Slate 700
  static const Color accent = Color(0xFF3B82F6);       // Modern Blue
  static const Color background = Color(0xFFF8FAFC);   // Slate 50
  static const Color surface = Colors.white;
  static const Color cardBorder = Color(0xFFE2E8F0);
  
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textMuted = Color(0xFF94A3B8);

  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);

  // Weather condition colors
  static const Color sunny = Color(0xFFF97316);
  static const Color rainy = Color(0xFF0284C7);
  static const Color cloudy = Color(0xFF64748B);
}

class ColorPaletteOption {
  final String token;
  final String koreanLabel;
  final String hex;
  final List<String> aliases;

  const ColorPaletteOption({
    required this.token,
    required this.koreanLabel,
    required this.hex,
    required this.aliases,
  });

  Color get colorValue => Color(int.parse(hex.replaceFirst('#', '0xFF')));
}

/// Canonical 12-color palette mapping between display labels (Korean) and storage tokens (English).
class AppColorTokens {
  static const List<ColorPaletteOption> palette = [
    ColorPaletteOption(
      token: 'Black',
      koreanLabel: '블랙',
      hex: '#1E1E1E',
      aliases: ['Black', '블랙', '검정', '검은색'],
    ),
    ColorPaletteOption(
      token: 'White',
      koreanLabel: '화이트',
      hex: '#F5F5F5',
      aliases: ['White', '화이트', '흰색', '백색'],
    ),
    ColorPaletteOption(
      token: 'Gray',
      koreanLabel: '그레이',
      hex: '#808080',
      aliases: ['Gray', 'Grey', '그레이', '회색'],
    ),
    ColorPaletteOption(
      token: 'Navy',
      koreanLabel: '네이비',
      hex: '#141E46',
      aliases: ['Navy', '네이비', '남색'],
    ),
    ColorPaletteOption(
      token: 'Blue',
      koreanLabel: '블루',
      hex: '#2864C8',
      aliases: ['Blue', '블루', '파랑', '파란색'],
    ),
    ColorPaletteOption(
      token: 'Beige',
      koreanLabel: '베이지',
      hex: '#E1CDAA',
      aliases: ['Beige', '베이지'],
    ),
    ColorPaletteOption(
      token: 'Brown',
      koreanLabel: '브라운',
      hex: '#784628',
      aliases: ['Brown', '브라운', '갈색'],
    ),
    ColorPaletteOption(
      token: 'Khaki',
      koreanLabel: '카키',
      hex: '#6B7A3C',
      aliases: ['Khaki', '카키'],
    ),
    ColorPaletteOption(
      token: 'Green',
      koreanLabel: '그린',
      hex: '#228B22',
      aliases: ['Green', '그린', '초록', '초록색'],
    ),
    ColorPaletteOption(
      token: 'Red',
      koreanLabel: '레드',
      hex: '#C82828',
      aliases: ['Red', '레드', '빨강', '빨간색'],
    ),
    ColorPaletteOption(
      token: 'Pink',
      koreanLabel: '핑크',
      hex: '#FFB6C1',
      aliases: ['Pink', '핑크', '분홍', '분홍색'],
    ),
    ColorPaletteOption(
      token: 'Yellow',
      koreanLabel: '옐로우',
      hex: '#FFD700',
      aliases: ['Yellow', '옐로우', '노랑', '노란색'],
    ),
  ];

  static final Map<String, String> paletteHexMap = {
    for (final option in palette) option.token: option.hex,
  };

  /// Finds the canonical [ColorPaletteOption] if [raw] matches a token or alias (case-insensitive).
  static ColorPaletteOption? findByTokenOrAlias(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    for (final option in palette) {
      if (option.token.toLowerCase() == lower) return option;
      for (final alias in option.aliases) {
        if (alias.toLowerCase() == lower) return option;
      }
    }
    return null;
  }

  /// Returns a user-facing label such as "네이비 (Navy)" for palette colors, or the raw string for free-text colors.
  static String displayLabel(String? raw, {bool includeToken = false}) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return '미지정';
    final matched = findByTokenOrAlias(trimmed);
    if (matched == null) return trimmed;
    return includeToken ? '${matched.koreanLabel} (${matched.token})' : matched.koreanLabel;
  }

  /// Resolves the search terms for SQLite color filtering:
  /// - If [raw] matches a canonical token or alias (e.g. 'Black' or '블랙'), returns all aliases for that color.
  /// - Otherwise returns `[raw.trim()]` so existing free-text search works unchanged.
  static List<String> searchTermsFor(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return const [];
    final matched = findByTokenOrAlias(trimmed);
    if (matched != null) {
      return matched.aliases;
    }
    return [trimmed];
  }
}
