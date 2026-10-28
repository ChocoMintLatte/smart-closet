import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';
import 'package:smart_closet/core/network/api_service.dart';
import 'package:dio/dio.dart';

class MockApiService extends ApiService {
  final AiAnalysisResult Function()? onSegmentAndTag;

  MockApiService({this.onSegmentAndTag});

  @override
  Future<AiAnalysisResult> segmentAndTag(File imageFile, {CancelToken? cancelToken}) async {
    if (onSegmentAndTag != null) {
      return onSegmentAndTag!();
    }
    throw UnimplementedError();
  }
}

void main() {
  group('F1 Reproduction: Incomplete / corrupt PNG accepted by AiAnalysisResult', () {
    test('F1-1: rejects clean_image_base64 with only PNG 8-byte signature', () {
      // 8 bytes PNG signature only, no chunks, no IHDR, no IDAT, no IEND
      final headerOnly = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final base64HeaderOnly = base64Encode(headerOnly);

      final json = {
        'clean_image_base64': base64HeaderOnly,
        'detected_attributes': <String, dynamic>{},
      };

      // F1 requirement: must reject header-only / incomplete PNG!
      expect(
        () => AiAnalysisResult.fromJson(json),
        throwsFormatException,
        reason: 'Header-only PNG must throw FormatException',
      );
    });

    test('F1-2: rejects clean_image_base64 with IHDR exceeding 1080px', () {
      // 1200x1000 PNG header (width=1200 > 1080)
      final bytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x04, 0xB0, // width = 1200
        0x00, 0x00, 0x03, 0xE8, // height = 1000
        0x08, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);

      final json = {
        'clean_image_base64': base64Encode(bytes),
        'detected_attributes': <String, dynamic>{},
      };

      expect(
        () => AiAnalysisResult.fromJson(json),
        throwsFormatException,
        reason: 'Dimensions exceeding 1080px must throw FormatException',
      );
    });
  });

  group('F5 Reproduction: temp file cleanup fails if handle is left open on error', () {
    test('F5: temp file cannot be deleted if RandomAccessFile is left open on Windows', () async {
      final tempDir = await Directory.systemTemp.createTemp('f5_test_');
      try {
        final testFile = File('${tempDir.path}/temp_test.png');
        final raf = await testFile.open(mode: FileMode.write);
        await raf.writeByte(1);
        // Note: raf is deliberately NOT closed here (simulating exception in writeFrom/flush without finally)

        // Attempting to delete open file on Windows:
        if (Platform.isWindows) {
          expect(
            () => testFile.deleteSync(),
            throwsA(isA<FileSystemException>()),
            reason: 'Deleting an open file on Windows must fail if not closed first',
          );
        }
        await raf.close();
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
