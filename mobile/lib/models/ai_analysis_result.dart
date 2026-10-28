import 'dart:convert';
import 'dart:typed_data';

class AiDetectedAttributes {
  final String? category;
  final String? subCategory;
  final String? color;
  final String? colorHex;
  final String? season;
  final String? pattern;
  final double confidence;
  final String categorySource;

  AiDetectedAttributes({
    this.category,
    this.subCategory,
    this.color,
    this.colorHex,
    this.season,
    this.pattern,
    this.confidence = 0.0,
    this.categorySource = 'unavailable',
  });

  factory AiDetectedAttributes.fromJson(Map<String, dynamic> json) {
    final color = json['color'] as String?;
    final colorHex = json['color_hex'] as String?;
    final categorySource = json['category_source'] as String? ?? 'unavailable';

    // Validate hex format: ^#[0-9A-Fa-f]{6}$
    String? validatedHex = colorHex;
    if (colorHex != null && !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(colorHex)) {
      validatedHex = null;
    }

    return AiDetectedAttributes(
      category: json['category'] as String?,
      subCategory: json['sub_category'] as String?,
      color: color,
      colorHex: validatedHex,
      season: json['season'] as String?,
      pattern: json['pattern'] as String?,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      categorySource: categorySource,
    );
  }

  Map<String, dynamic> toJson() => {
        'category': category,
        'sub_category': subCategory,
        'color': color,
        'color_hex': colorHex,
        'season': season,
        'pattern': pattern,
        'confidence': confidence,
        'category_source': categorySource,
      };
}

/// Validates complete PNG structure, dimensions, and chunks without third-party dependencies.
void validatePngStructure(Uint8List bytes, {int maxDimension = 1080}) {
  if (bytes.length < 45) { // 8 sig + 25 IHDR + 12 IEND
    throw const FormatException('PNG data too short to be a valid image file');
  }

  // Check 8-byte signature: 89 50 4E 47 0D 0A 1A 0A
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (int i = 0; i < 8; i++) {
    if (bytes[i] != sig[i]) {
      throw const FormatException('Decoded image is not a valid PNG (invalid signature)');
    }
  }

  int offset = 8;
  bool seenIhdr = false;
  bool seenIdat = false;
  bool seenIend = false;

  final byteData = ByteData.sublistView(bytes);

  while (offset + 12 <= bytes.length) {
    final length = byteData.getUint32(offset, Endian.big);
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));

    if (offset + 12 + length > bytes.length) {
      throw FormatException('Truncated PNG: chunk $type requires ${12 + length} bytes but file ends prematurely');
    }

    if (!seenIhdr) {
      if (type != 'IHDR' || length != 13) {
        throw const FormatException('First PNG chunk must be IHDR with length 13');
      }
      final width = byteData.getUint32(offset + 8, Endian.big);
      final height = byteData.getUint32(offset + 12, Endian.big);
      if (width == 0 || height == 0) {
        throw const FormatException('Invalid PNG dimensions (0px)');
      }
      if (width > maxDimension || height > maxDimension) {
        throw FormatException('PNG dimensions (${width}x$height) exceed maximum allowed ${maxDimension}px');
      }
      seenIhdr = true;
    } else if (type == 'IDAT') {
      if (length > 0) {
        seenIdat = true;
      }
    } else if (type == 'IEND') {
      seenIend = true;
      if (offset + 12 != bytes.length) {
        throw const FormatException('Trailing bytes detected after PNG IEND chunk');
      }
      break;
    }

    offset += 12 + length; // 4 len + 4 type + length data + 4 crc
  }

  if (!seenIhdr || !seenIdat || !seenIend) {
    throw const FormatException('Incomplete PNG: missing required chunks (IHDR/IDAT/IEND)');
  }
}

class AiAnalysisResult {
  final String cleanImageBase64;
  final Uint8List cleanPngBytes;
  final AiDetectedAttributes detectedAttributes;

  AiAnalysisResult({
    required this.cleanImageBase64,
    required this.cleanPngBytes,
    required this.detectedAttributes,
  });

  factory AiAnalysisResult.fromJson(Map<String, dynamic> json) {
    final cleanBase64 = json['clean_image_base64'] as String?;
    if (cleanBase64 == null || cleanBase64.isEmpty) {
      throw const FormatException('clean_image_base64 is missing or empty');
    }

    // Safety limit: 12MB base64 string limit before decoding
    const maxBase64Length = (12 * 1024 * 1024 * 4) ~/ 3 + 1024;
    if (cleanBase64.length > maxBase64Length) {
      throw const FormatException('clean_image_base64 payload exceeds 12MB response limit');
    }

    // Decode and validate PNG bytes
    final Uint8List bytes;
    try {
      bytes = base64Decode(cleanBase64);
    } catch (e) {
      throw FormatException('Invalid Base64 in clean_image_base64: $e');
    }

    if (bytes.length > 8 * 1024 * 1024) {
      throw const FormatException('Decoded image size exceeds 8MB limit');
    }

    // Validate complete PNG chunk structure, header, dimensions <= 1080px, IDAT and IEND
    validatePngStructure(bytes, maxDimension: 1080);

    final rawAttrs = json['detected_attributes'];
    if (rawAttrs is! Map<String, dynamic>) {
      throw const FormatException('detected_attributes is missing or invalid');
    }

    final attrs = AiDetectedAttributes.fromJson(rawAttrs);

    return AiAnalysisResult(
      cleanImageBase64: cleanBase64,
      cleanPngBytes: bytes,
      detectedAttributes: attrs,
    );
  }
}
