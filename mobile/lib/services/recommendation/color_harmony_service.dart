import 'dart:math' as math;
import '../../models/clothes_item.dart';

enum ColorHarmonyType {
  neutral('뉴트럴 조화'),
  toneOnTone('톤온톤 조화'),
  monochrome('모노크롬 조화'),
  analogous('유사색 조화'),
  complementary('보색 조화'),
  other('캐주얼 배색'),
  unknown('색상 정보 부족');

  final String label;
  const ColorHarmonyType(this.label);
}

class HslColorValue {
  final int r;
  final int g;
  final int b;
  final double h; // [0, 360)
  final double s; // [0, 1]
  final double l; // [0, 1]

  const HslColorValue({
    required this.r,
    required this.g,
    required this.b,
    required this.h,
    required this.s,
    required this.l,
  });

  /// Achromatic / neutral detection per WEEK6_DESIGN.md section 7.2:
  /// S < 0.12 OR L <= 0.12 (near-black) OR L >= 0.92 (near-white).
  bool get isNeutral => s < 0.12 || l <= 0.12 || l >= 0.92;
}

class ResolvedColor {
  final String? hex;
  final String? name;
  final HslColorValue? hsl;
  final bool isUnknown;

  const ResolvedColor._({
    this.hex,
    this.name,
    this.hsl,
    required this.isUnknown,
  });

  const ResolvedColor.unknown() : this._(isUnknown: true);

  factory ResolvedColor.known({
    required String hex,
    String? name,
    required HslColorValue hsl,
  }) {
    return ResolvedColor._(
      hex: hex,
      name: name,
      hsl: hsl,
      isUnknown: false,
    );
  }
}

class ColorHarmonyEvaluation {
  final double score; // [0, 100]
  final ColorHarmonyType type;
  final String label;
  final String reason;
  final bool hasUnknownColor;

  const ColorHarmonyEvaluation({
    required this.score,
    required this.type,
    required this.label,
    required this.reason,
    required this.hasUnknownColor,
  });
}

class OutfitColorEvaluation {
  final double score; // [0, 100]
  final ColorHarmonyType primaryType;
  final String summaryLabel;
  final String reason;
  final bool hasUnknownColor;
  final List<String> missingInfo;

  const OutfitColorEvaluation({
    required this.score,
    required this.primaryType,
    required this.summaryLabel,
    required this.reason,
    required this.hasUnknownColor,
    required this.missingInfo,
  });
}

class ColorHarmonyService {
  const ColorHarmonyService();

  static final RegExp _hexRegex = RegExp(r'^#?([0-9A-Fa-f]{6})$');

  /// Canonical 12-color palette + Korean/legacy aliases (case-insensitive keys).
  static const Map<String, String> _namedPaletteHex = {
    'black': '#1E1E1E',
    '검정': '#1E1E1E',
    '검은색': '#1E1E1E',
    '블랙': '#1E1E1E',
    'white': '#F5F5F5',
    '흰색': '#F5F5F5',
    '백색': '#F5F5F5',
    '화이트': '#F5F5F5',
    'gray': '#808080',
    'grey': '#808080',
    '회색': '#808080',
    '그레이': '#808080',
    'charcoal': '#36454F',
    '차콜': '#36454F',
    'navy': '#141E46',
    '남색': '#141E46',
    '네이비': '#141E46',
    'blue': '#2864C8',
    '파랑': '#2864C8',
    '파란색': '#2864C8',
    '블루': '#2864C8',
    'skyblue': '#87CEEB',
    'sky blue': '#87CEEB',
    '하늘색': '#87CEEB',
    '스카이블루': '#87CEEB',
    'beige': '#E1CDAA',
    '베이지': '#E1CDAA',
    'ivory': '#F5F5DC',
    'cream': '#F5F5DC',
    '아이보리': '#F5F5DC',
    '크림': '#F5F5DC',
    'brown': '#784628',
    '갈색': '#784628',
    '브라운': '#784628',
    'khaki': '#6B7A3C',
    '카키': '#6B7A3C',
    'green': '#228B22',
    '초록': '#228B22',
    '초록색': '#228B22',
    '그린': '#228B22',
    'red': '#C82828',
    '빨강': '#C82828',
    '빨간색': '#C82828',
    '레드': '#C82828',
    'pink': '#FFB6C1',
    '분홍': '#FFB6C1',
    '분홍색': '#FFB6C1',
    '핑크': '#FFB6C1',
    'yellow': '#FFD700',
    '노랑': '#FFD700',
    '노란색': '#FFD700',
    '옐로우': '#FFD700',
  };

  /// Parses `#RRGGBB` or `RRGGBB` strictly (6 hex digits). Returns null if invalid.
  static HslColorValue? parseHexToHsl(String? rawHex) {
    if (rawHex == null) return null;
    final trimmed = rawHex.trim();
    final match = _hexRegex.firstMatch(trimmed);
    if (match == null) return null;
    final hexDigits = match.group(1)!;
    final intVal = int.tryParse(hexDigits, radix: 16);
    if (intVal == null) return null;
    final r = (intVal >> 16) & 0xFF;
    final g = (intVal >> 8) & 0xFF;
    final b = intVal & 0xFF;
    return rgbToHsl(r, g, b);
  }

  /// Pure RGB [0..255] to HSL (h in [0, 360), s in [0, 1], l in [0, 1]).
  static HslColorValue rgbToHsl(int r, int g, int b) {
    final rc = r.clamp(0, 255);
    final gc = g.clamp(0, 255);
    final bc = b.clamp(0, 255);

    final rf = rc / 255.0;
    final gf = gc / 255.0;
    final bf = bc / 255.0;

    final cMax = math.max(rf, math.max(gf, bf));
    final cMin = math.min(rf, math.min(gf, bf));
    final delta = cMax - cMin;

    final l = (cMax + cMin) / 2.0;

    double h = 0.0;
    double s = 0.0;

    if (delta > 0.0) {
      s = delta / (1.0 - (2.0 * l - 1.0).abs());
      if (cMax == rf) {
        h = 60.0 * (((gf - bf) / delta) % 6.0);
      } else if (cMax == gf) {
        h = 60.0 * (((bf - rf) / delta) + 2.0);
      } else {
        h = 60.0 * (((rf - gf) / delta) + 4.0);
      }
      h = h % 360.0;
      if (h < 0.0) h += 360.0;
    }

    return HslColorValue(
      r: rc,
      g: gc,
      b: bc,
      h: h,
      s: s.clamp(0.0, 1.0),
      l: l.clamp(0.0, 1.0),
    );
  }

  /// Circular hue distance in [0, 180].
  static double hueDistance(double h1, double h2) {
    final a = ((h1 % 360.0) + 360.0) % 360.0;
    final b = ((h2 % 360.0) + 360.0) % 360.0;
    final diff = (a - b).abs();
    return math.min(diff, 360.0 - diff);
  }

  /// Resolves a [ClothesItem]'s color using:
  /// 1. Valid `#RRGGBB` in `colorHex`
  /// 2. Named color lookup in `_namedPaletteHex` via `color`
  /// 3. Otherwise `ResolvedColor.unknown()`
  ResolvedColor resolveItemColor(ClothesItem item) {
    return resolveColor(colorHex: item.colorHex, colorName: item.color);
  }

  ResolvedColor resolveColor({String? colorHex, String? colorName}) {
    final fromHex = parseHexToHsl(colorHex);
    if (fromHex != null) {
      final cleanHex = '#${colorHex!.trim().replaceFirst('#', '').toUpperCase()}';
      return ResolvedColor.known(
        hex: cleanHex,
        name: colorName?.trim(),
        hsl: fromHex,
      );
    }

    final trimmedName = colorName?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty) {
      final mappedHex = _namedPaletteHex[trimmedName.toLowerCase()];
      if (mappedHex != null) {
        final hsl = parseHexToHsl(mappedHex)!;
        return ResolvedColor.known(
          hex: mappedHex,
          name: trimmedName,
          hsl: hsl,
        );
      }
    }

    return const ResolvedColor.unknown();
  }

  /// Evaluates color harmony between two clothing items symmetrically (0~100 scale).
  ColorHarmonyEvaluation evaluatePair(ClothesItem a, ClothesItem b) {
    return evaluateResolvedPair(resolveItemColor(a), resolveItemColor(b));
  }

  /// Evaluates color harmony between two resolved colors symmetrically (0~100 scale).
  ColorHarmonyEvaluation evaluateResolvedPair(
    ResolvedColor colorA,
    ResolvedColor colorB,
  ) {
    if (colorA.isUnknown || colorB.isUnknown || colorA.hsl == null || colorB.hsl == null) {
      return const ColorHarmonyEvaluation(
        score: 50.0,
        type: ColorHarmonyType.unknown,
        label: '색상 정보 부족',
        reason: '색상 정보가 부족하여 중립 점수(50점)로 계산되었습니다.',
        hasUnknownColor: true,
      );
    }

    final hslA = colorA.hsl!;
    final hslB = colorB.hsl!;
    final neutralA = hslA.isNeutral;
    final neutralB = hslB.isNeutral;
    final deltaL = (hslA.l - hslB.l).abs();

    // Priority 2: At least one is neutral/achromatic (never interpret neutral hue as chromatic)
    if (neutralA || neutralB) {
      if (neutralA != neutralB) {
        return const ColorHarmonyEvaluation(
          score: 92.0,
          type: ColorHarmonyType.neutral,
          label: '뉴트럴 포인트 조화',
          reason: '무채색 베이스에 포인트 색상을 매치한 안정적인 조합입니다.',
          hasUnknownColor: false,
        );
      }
      if (deltaL >= 0.25) {
        return const ColorHarmonyEvaluation(
          score: 90.0,
          type: ColorHarmonyType.neutral,
          label: '뉴트럴 대비 조화',
          reason: '명도 대비가 뚜렷한 깔끔한 모노톤 조합입니다.',
          hasUnknownColor: false,
        );
      }
      return const ColorHarmonyEvaluation(
        score: 84.0,
        type: ColorHarmonyType.neutral,
        label: '뉴트럴 모노크롬 조화',
        reason: '차분하고 통일감 있는 무채색 원톤 조합입니다.',
        hasUnknownColor: false,
      );
    }

    // Priority 3~7: Both are chromatic
    final deltaH = hueDistance(hslA.h, hslB.h);

    if (deltaH <= 18.0) {
      if (deltaL >= 0.15) {
        return const ColorHarmonyEvaluation(
          score: 95.0,
          type: ColorHarmonyType.toneOnTone,
          label: '톤온톤 조화',
          reason: '동일 계열 색상에서 명도 차이를 준 세련된 톤온톤 조합입니다.',
          hasUnknownColor: false,
        );
      }
      return const ColorHarmonyEvaluation(
        score: 80.0,
        type: ColorHarmonyType.monochrome,
        label: '모노크롬 조화',
        reason: '비슷한 색상과 밝기로 통일감을 준 원톤 조합입니다.',
        hasUnknownColor: false,
      );
    }

    if (deltaH <= 45.0) {
      return const ColorHarmonyEvaluation(
        score: 86.0,
        type: ColorHarmonyType.analogous,
        label: '유사색 조화',
        reason: '인접한 색상환 계열이 자연스럽게 어우러지는 유사색 조합입니다.',
        hasUnknownColor: false,
      );
    }

    if (deltaH >= 145.0) {
      final hasCalmTone = hslA.s <= 0.65 ||
          hslB.s <= 0.65 ||
          hslA.l <= 0.30 ||
          hslB.l <= 0.30 ||
          hslA.l >= 0.70 ||
          hslB.l >= 0.70;
      if (hasCalmTone) {
        return const ColorHarmonyEvaluation(
          score: 88.0,
          type: ColorHarmonyType.complementary,
          label: '보색 조화',
          reason: '차분한 톤을 바탕으로 대비감을 살린 보색 조합입니다.',
          hasUnknownColor: false,
        );
      }
      return const ColorHarmonyEvaluation(
        score: 74.0,
        type: ColorHarmonyType.complementary,
        label: '고채도 보색 대비',
        reason: '선명한 보색 대비가 강한 포인트 조합입니다.',
        hasUnknownColor: false,
      );
    }

    // 45 < deltaH < 145
    if (hslA.s <= 0.45 || hslB.s <= 0.45) {
      return const ColorHarmonyEvaluation(
        score: 68.0,
        type: ColorHarmonyType.other,
        label: '완화된 캐주얼 배색',
        reason: '낮은 채도의 색상이 포함되어 무난하게 어울리는 배색입니다.',
        hasUnknownColor: false,
      );
    }

    return const ColorHarmonyEvaluation(
      score: 55.0,
      type: ColorHarmonyType.other,
      label: '대비 강한 배색',
      reason: '서로 다른 색상 계열이 강하게 대비되는 조합입니다.',
      hasUnknownColor: false,
    );
  }

  /// Evaluates overall outfit color harmony as the arithmetic mean of all distinct item pairs.
  /// Order-independent: canonicalizes items before pair evaluation.
  OutfitColorEvaluation evaluateOutfit(List<ClothesItem> items) {
    if (items.length < 2) {
      final singleKnown = items.isNotEmpty && !resolveItemColor(items.first).isUnknown;
      return OutfitColorEvaluation(
        score: 50.0,
        primaryType: ColorHarmonyType.unknown,
        summaryLabel: '색상 정보 부족',
        reason: '비교할 의류 조합이 부족합니다.',
        hasUnknownColor: !singleKnown,
        missingInfo: singleKnown ? const [] : const ['색상 정보 부족'],
      );
    }

    // Sort a local copy by clothesId ascending so pair iteration order is always deterministic.
    final ordered = List<ClothesItem>.from(items)
      ..sort((a, b) => a.clothesId.compareTo(b.clothesId));

    final resolved = ordered.map(resolveItemColor).toList();
    final hasUnknown = resolved.any((c) => c.isUnknown);

    final pairEvaluations = <ColorHarmonyEvaluation>[];
    for (int i = 0; i < resolved.length; i++) {
      for (int j = i + 1; j < resolved.length; j++) {
        pairEvaluations.add(evaluateResolvedPair(resolved[i], resolved[j]));
      }
    }

    double sum = 0.0;
    for (final eval in pairEvaluations) {
      sum += eval.score;
    }
    final avgScore = (sum / pairEvaluations.length).clamp(0.0, 100.0);

    // Choose representative evaluation: highest scoring known pair, or first if all unknown.
    ColorHarmonyEvaluation representative = pairEvaluations.first;
    for (final eval in pairEvaluations) {
      if (representative.hasUnknownColor && !eval.hasUnknownColor) {
        representative = eval;
      } else if (eval.hasUnknownColor == representative.hasUnknownColor &&
          eval.score > representative.score) {
        representative = eval;
      }
    }

    final missingInfo = hasUnknown ? const <String>['색상 정보 부족'] : const <String>[];
    final reason = hasUnknown && pairEvaluations.length > 1
        ? '${representative.reason} (일부 의류 색상 정보 부족)'
        : representative.reason;

    return OutfitColorEvaluation(
      score: avgScore,
      primaryType: hasUnknown && pairEvaluations.every((e) => e.hasUnknownColor)
          ? ColorHarmonyType.unknown
          : representative.type,
      summaryLabel: hasUnknown && pairEvaluations.every((e) => e.hasUnknownColor)
          ? '색상 정보 부족'
          : representative.label,
      reason: reason,
      hasUnknownColor: hasUnknown,
      missingInfo: missingInfo,
    );
  }
}

const colorHarmonyService = ColorHarmonyService();
