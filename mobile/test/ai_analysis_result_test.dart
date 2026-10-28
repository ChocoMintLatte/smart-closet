import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';

void main() {
  group('AiAnalysisResult & Validation Tests', () {
    final validPngBytes = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);
    final validBase64 = base64Encode(validPngBytes);

    test('parses valid AI analysis response correctly', () {
      final json = {
        'clean_image_base64': validBase64,
        'detected_attributes': {
          'category': '상의',
          'sub_category': null,
          'color': 'Navy',
          'color_hex': '#141E46',
          'season': null,
          'pattern': null,
          'confidence': 0.0,
          'category_source': 'heuristic',
        },
      };

      final result = AiAnalysisResult.fromJson(json);
      expect(result.cleanPngBytes, hasLength(validPngBytes.length));
      expect(result.detectedAttributes.category, equals('상의'));
      expect(result.detectedAttributes.color, equals('Navy'));
      expect(result.detectedAttributes.colorHex, equals('#141E46'));
      expect(result.detectedAttributes.categorySource, equals('heuristic'));
      expect(result.detectedAttributes.confidence, equals(0.0));
    });

    test('rejects invalid Base64 string', () {
      final json = {
        'clean_image_base64': 'not-base64!',
        'detected_attributes': {},
      };

      expect(() => AiAnalysisResult.fromJson(json), throwsFormatException);
    });

    test('rejects non-PNG bytes (missing PNG signature)', () {
      final notPngBase64 = base64Encode(utf8.encode('Hello World'));
      final json = {
        'clean_image_base64': notPngBase64,
        'detected_attributes': {},
      };

      expect(() => AiAnalysisResult.fromJson(json), throwsFormatException);
    });

    test('nullifies invalid color_hex format', () {
      final json = {
        'clean_image_base64': validBase64,
        'detected_attributes': {
          'color': 'Blue',
          'color_hex': 'not-a-hex',
        },
      };

      final result = AiAnalysisResult.fromJson(json);
      expect(result.detectedAttributes.colorHex, isNull);
    });

    test('LocalFileManager atomic saveCleanImageFromBase64 verifies PNG and renames', () async {
      final tempDir = await Directory.systemTemp.createTemp('file_mgr_test_');
      try {
        final manager = LocalFileManager.inDirectory(tempDir);
        final path = await manager.saveCleanImageFromBase64(validBase64);

        expect(path, startsWith('clothes/clean_'));
        expect(path, endsWith('.png'));

        final resolved = await manager.resolveFile(path);
        expect(resolved, isNotNull);
        expect(await resolved!.exists(), isTrue);
        expect(await resolved.readAsBytes(), equals(validPngBytes));

        // Ensure temp file was cleaned up / renamed
        final dir = Directory(p.join(tempDir.path, 'clothes'));
        final tempFiles = dir.listSync().where((f) => p.basename(f.path).startsWith('temp_'));
        expect(tempFiles, isEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('LocalFileManager rejects non-PNG data in saveCleanImageFromBase64', () async {
      final tempDir = await Directory.systemTemp.createTemp('file_mgr_test2_');
      try {
        final manager = LocalFileManager.inDirectory(tempDir);
        final notPngBase64 = base64Encode(utf8.encode('Not a PNG image file'));

        expect(
          () => manager.saveCleanImageFromBase64(notPngBase64, validatePng: true),
          throwsA(isA<FormatException>()),
        );
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
