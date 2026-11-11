import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/services/recommendation/color_harmony_service.dart';

ClothesItem _item({
  required int id,
  String category = '상의',
  String? color,
  String? colorHex,
}) {
  return ClothesItem(
    clothesId: id,
    imagePath: 'clothes/$id.jpg',
    category: category,
    color: color,
    colorHex: colorHex,
    createdAt: DateTime.utc(2026, 11, 4),
  );
}

void main() {
  const service = ColorHarmonyService();

  group('ColorHarmonyService - RGB/HSL & Hue Distance', () {
    test('converts known RGB values to accurate HSL', () {
      final red = ColorHarmonyService.rgbToHsl(255, 0, 0);
      expect(red.h, closeTo(0.0, 1e-6));
      expect(red.s, closeTo(1.0, 1e-6));
      expect(red.l, closeTo(0.5, 1e-6));
      expect(red.isNeutral, isFalse);

      final green = ColorHarmonyService.rgbToHsl(0, 255, 0);
      expect(green.h, closeTo(120.0, 1e-6));
      expect(green.s, closeTo(1.0, 1e-6));
      expect(green.l, closeTo(0.5, 1e-6));

      final blue = ColorHarmonyService.rgbToHsl(0, 0, 255);
      expect(blue.h, closeTo(240.0, 1e-6));
      expect(blue.s, closeTo(1.0, 1e-6));
      expect(blue.l, closeTo(0.5, 1e-6));

      final gray = ColorHarmonyService.rgbToHsl(128, 128, 128);
      expect(gray.s, closeTo(0.0, 1e-6));
      expect(gray.l, closeTo(128.0 / 255.0, 1e-6));
      expect(gray.isNeutral, isTrue);
    });

    test('computes circular hue distance across 359° and 1° boundary', () {
      expect(ColorHarmonyService.hueDistance(359.0, 1.0), closeTo(2.0, 1e-9));
      expect(ColorHarmonyService.hueDistance(1.0, 359.0), closeTo(2.0, 1e-9));
      expect(ColorHarmonyService.hueDistance(10.0, 190.0), closeTo(180.0, 1e-9));
      expect(ColorHarmonyService.hueDistance(350.0, 20.0), closeTo(30.0, 1e-9));
    });
  });

  group('ColorHarmonyService - Color Resolution & Fallbacks', () {
    test('prefers valid #RRGGBB over color name, falls back to palette or unknown', () {
      // Valid hex takes priority over conflicting color name
      final hexFirst = service.resolveColor(colorHex: '#2864C8', colorName: 'Red');
      expect(hexFirst.isUnknown, isFalse);
      expect(hexFirst.hex, '#2864C8');

      // Invalid hex falls back to known palette name
      final fallbackPalette = service.resolveColor(colorHex: '#FFF', colorName: 'navy');
      expect(fallbackPalette.isUnknown, isFalse);
      expect(fallbackPalette.hex, '#141E46');

      final koreanPalette = service.resolveColor(colorHex: 'invalid', colorName: '베이지');
      expect(koreanPalette.isUnknown, isFalse);
      expect(koreanPalette.hex, '#E1CDAA');

      // Unknown when both hex and name are invalid/missing (never defaults to Black)
      final unknown1 = service.resolveColor(colorHex: '#12345', colorName: 'UnknownNeon');
      expect(unknown1.isUnknown, isTrue);
      expect(unknown1.hex, isNull);

      final unknown2 = service.resolveColor(colorHex: null, colorName: '   ');
      expect(unknown2.isUnknown, isTrue);
    });
  });

  group('ColorHarmonyService - Harmony Classification & Symmetry', () {
    test('classifies neutral, tone-on-tone, monochrome, analogous, complementary, other, unknown', () {
      final black = _item(id: 1, colorHex: '#1E1E1E', color: 'Black');
      final white = _item(id: 2, colorHex: '#F5F5F5', color: 'White');
      final gray = _item(id: 3, colorHex: '#808080', color: 'Gray');
      final navy = _item(id: 4, colorHex: '#141E46', color: 'Navy');
      final blue = _item(id: 5, colorHex: '#2864C8', color: 'Blue');
      final beige = _item(id: 6, colorHex: '#E1CDAA', color: 'Beige');
      final khaki = _item(id: 7, colorHex: '#6B7A3C', color: 'Khaki');
      final red = _item(id: 8, colorHex: '#C82828', color: 'Red');
      final unknown = _item(id: 9, colorHex: null, color: null);

      // 1. Unknown -> 50.0 (never 100 or Black)
      final unkEval = service.evaluatePair(unknown, navy);
      expect(unkEval.type, ColorHarmonyType.unknown);
      expect(unkEval.score, 50.0);
      expect(unkEval.hasUnknownColor, isTrue);

      // 2. Neutral + Chromatic -> 92.0 (Gray hue=0 must NOT be treated as Red monochrome!)
      final grayRed = service.evaluatePair(gray, red);
      expect(grayRed.type, ColorHarmonyType.neutral);
      expect(grayRed.score, 92.0);

      // 3. Neutral + Neutral high contrast -> 90.0, low contrast -> 84.0
      expect(service.evaluatePair(black, white).score, 90.0);
      expect(service.evaluatePair(black, black).score, 84.0);

      // 4. Tone-on-tone: Navy + Blue -> 95.0
      final navyBlue = service.evaluatePair(navy, blue);
      expect(navyBlue.type, ColorHarmonyType.toneOnTone);
      expect(navyBlue.score, 95.0);

      // 5. Monochrome: Navy + Navy -> 80.0
      final navyNavy = service.evaluatePair(navy, _item(id: 40, colorHex: '#141E46'));
      expect(navyNavy.type, ColorHarmonyType.monochrome);
      expect(navyNavy.score, 80.0);

      // 6. Analogous: Beige + Khaki -> 86.0
      final beigeKhaki = service.evaluatePair(beige, khaki);
      expect(beigeKhaki.type, ColorHarmonyType.analogous);
      expect(beigeKhaki.score, 86.0);

      // 7. Complementary: Navy + Beige -> 88.0
      final navyBeige = service.evaluatePair(navy, beige);
      expect(navyBeige.type, ColorHarmonyType.complementary);
      expect(navyBeige.score, 88.0);

      // 8. Other clash: Red + Blue -> 55.0
      final redBlue = service.evaluatePair(red, blue);
      expect(redBlue.type, ColorHarmonyType.other);
      expect(redBlue.score, 55.0);
    });

    test('is strictly symmetric for all pairs (A, B) vs (B, A)', () {
      final items = [
        _item(id: 1, colorHex: '#1E1E1E', color: 'Black'),
        _item(id: 2, colorHex: '#F5F5F5', color: 'White'),
        _item(id: 3, colorHex: '#808080', color: 'Gray'),
        _item(id: 4, colorHex: '#141E46', color: 'Navy'),
        _item(id: 5, colorHex: '#2864C8', color: 'Blue'),
        _item(id: 6, colorHex: '#E1CDAA', color: 'Beige'),
        _item(id: 7, colorHex: '#6B7A3C', color: 'Khaki'),
        _item(id: 8, colorHex: '#C82828', color: 'Red'),
        _item(id: 9, colorHex: null, color: null),
      ];

      for (final a in items) {
        for (final b in items) {
          final ab = service.evaluatePair(a, b);
          final ba = service.evaluatePair(b, a);
          expect(ab.score, equals(ba.score));
          expect(ab.type, equals(ba.type));
          expect(ab.label, equals(ba.label));
          expect(ab.reason, equals(ba.reason));
          expect(ab.hasUnknownColor, equals(ba.hasUnknownColor));
        }
      }
    });

    test('evaluates 3-item outfit as mean of all 3 distinct pairs regardless of order', () {
      final navyTop = _item(id: 1, category: '상의', colorHex: '#141E46');
      final beigeBottom = _item(id: 2, category: '하의', colorHex: '#E1CDAA');
      final whiteOuter = _item(id: 3, category: '아우터', colorHex: '#F5F5F5');

      // Pairs: (Navy, Beige)=88, (Navy, White)=92, (Beige, White)=92 -> mean = 272 / 3 = 90.666...
      final eval1 = service.evaluateOutfit([navyTop, beigeBottom, whiteOuter]);
      final eval2 = service.evaluateOutfit([whiteOuter, beigeBottom, navyTop]);

      expect(eval1.score, closeTo(272.0 / 3.0, 1e-9));
      expect(eval1.score, equals(eval2.score));
      expect(eval1.hasUnknownColor, isFalse);
      expect(eval1.missingInfo, isEmpty);
    });
  });
}
