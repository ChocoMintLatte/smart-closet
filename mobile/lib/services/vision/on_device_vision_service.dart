import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/storage/zip_archive.dart';
import '../../models/ai_analysis_result.dart';

// shortcut: native ML Kit Subject Segmentation is Android-only; non-Android platforms use pure-Dart border flood-fill fallback; add iOS Vision VNGenerateForegroundInstanceMaskRequest if iOS target is added
class OnDeviceVisionService {
  static const MethodChannel defaultChannel =
      MethodChannel('com.smartcloset.app/on_device_vision');
  static const int maxFileSizeBytes = 15 * 1024 * 1024;
  static const int maxDimension = 1080;
  static const int minForegroundPixels = 32;

  final MethodChannel _channel;
  final bool _isAndroid;

  OnDeviceVisionService({
    MethodChannel? channel,
    bool? isAndroidOverride,
  })  : _channel = channel ?? defaultChannel,
        _isAndroid = isAndroidOverride ?? Platform.isAndroid;

  static void _checkNotCancelled(CancelToken? token, String path) {
    if (token != null && token.isCancelled) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: path),
        reason: token.cancelError?.error ?? 'Cancelled',
      );
    }
  }

  /// Decodes image bytes into tightly packed RGBA8888 pixels, downscaling > 1080px.
  Future<({Uint8List rgba, int width, int height})> decodeRgba(
    Uint8List bytes,
  ) async {
    try {
      ui.Codec? probeCodec;
      ui.FrameInfo? probeFrame;
      int origW;
      int origH;
      try {
        probeCodec = await ui.instantiateImageCodec(bytes);
        probeFrame = await probeCodec.getNextFrame();
        origW = probeFrame.image.width;
        origH = probeFrame.image.height;

        if (origW <= maxDimension && origH <= maxDimension) {
          final bd =
              await probeFrame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (bd == null) {
            throw const FormatException('Failed to read decoded RGBA pixel data');
          }
          return (
            rgba: bd.buffer.asUint8List(),
            width: origW,
            height: origH,
          );
        }
      } finally {
        probeFrame?.image.dispose();
        probeCodec?.dispose();
      }

      final int? targetWidth = origW >= origH ? maxDimension : null;
      final int? targetHeight = origH > origW ? maxDimension : null;

      ui.Codec? scaledCodec;
      ui.FrameInfo? scaledFrame;
      try {
        scaledCodec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        );
        scaledFrame = await scaledCodec.getNextFrame();
        final bd =
            await scaledFrame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) {
          throw const FormatException('Failed to read resized RGBA pixel data');
        }
        return (
          rgba: bd.buffer.asUint8List(),
          width: scaledFrame.image.width,
          height: scaledFrame.image.height,
        );
      } finally {
        scaledFrame?.image.dispose();
        scaledCodec?.dispose();
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        '이미지 파일을 읽을 수 없습니다. 손상되지 않은 사진 파일을 선택해 주세요.',
      );
    }
  }

  /// Encodes RGBA8888 pixel data into a standard 8-bit PNG without external packages.
  static Uint8List encodeRgbaPng(Uint8List rgba, int width, int height) {
    if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
      throw const FormatException('Invalid RGBA buffer dimensions for PNG encoding');
    }

    Uint8List chunk(String type, List<int> data) {
      final typeBytes = ascii.encode(type);
      final crcInput = Uint8List.fromList([...typeBytes, ...data]);
      final crc = ZipArchive.crc32(crcInput);
      final bd = ByteData(8 + data.length + 4);
      bd.setUint32(0, data.length, Endian.big);
      for (int i = 0; i < 4; i++) {
        bd.setUint8(4 + i, typeBytes[i]);
      }
      for (int i = 0; i < data.length; i++) {
        bd.setUint8(8 + i, data[i]);
      }
      bd.setUint32(8 + data.length, crc, Endian.big);
      return bd.buffer.asUint8List();
    }

    final ihdr = ByteData(13);
    ihdr.setUint32(0, width, Endian.big);
    ihdr.setUint32(4, height, Endian.big);
    ihdr.setUint8(8, 8);
    ihdr.setUint8(9, 6);
    ihdr.setUint8(10, 0);
    ihdr.setUint8(11, 0);
    ihdr.setUint8(12, 0);

    final rowStride = 1 + width * 4;
    final scanlines = Uint8List(height * rowStride);
    final rowByteLen = width * 4;
    for (int y = 0; y < height; y++) {
      final dstStart = y * rowStride;
      scanlines[dstStart] = 0;
      scanlines.setRange(
        dstStart + 1,
        dstStart + 1 + rowByteLen,
        rgba,
        y * rowByteLen,
      );
    }

    final compressed = ZLibCodec().encode(scanlines);
    final builder = BytesBuilder(copy: false);
    builder.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
    builder.add(chunk('IHDR', ihdr.buffer.asUint8List()));
    builder.add(chunk('IDAT', compressed));
    builder.add(chunk('IEND', const []));
    return builder.toBytes();
  }

  /// Returns true only when the whole image is nearly pitch-black (lens covered / severe underexposure),
  /// avoiding false positives on dark garments photographed against a normal background.
  static bool isTooDarkRgba(Uint8List rgba, int width, int height) {
    final totalPixels = width * height;
    if (totalPixels <= 0 || rgba.length != totalPixels * 4) return false;
    final stride = math.max(1, totalPixels ~/ 10000);
    int sampled = 0;
    int brightCount = 0;
    double lumaSum = 0.0;
    for (int idx = 0; idx < totalPixels; idx += stride) {
      final off = idx * 4;
      if (rgba[off + 3] < 128) continue;
      final luma =
          0.299 * rgba[off] + 0.587 * rgba[off + 1] + 0.114 * rgba[off + 2];
      lumaSum += luma;
      if (luma > 45.0) brightCount++;
      sampled++;
    }
    if (sampled == 0) return false;
    final meanLuma = lumaSum / sampled;
    final brightRatio = brightCount / sampled;
    return meanLuma < 18.0 && brightRatio < 0.02;
  }

  /// Preserves existing transparent cutouts (>=5% transparent pixels) or removes uniform
  /// outer background via border-seeded 4-connected BFS flood fill.
  static Uint8List removeBackgroundRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final totalPixels = width * height;
    if (totalPixels == 0 || rgba.length != totalPixels * 4) {
      throw const FormatException('Invalid RGBA image data');
    }

    int transparentCount = 0;
    for (int i = 3; i < rgba.length; i += 4) {
      if (rgba[i] < 128) transparentCount++;
    }
    if (transparentCount / totalPixels >= 0.05) {
      return Uint8List.fromList(rgba);
    }

    final borderR = <int>[];
    final borderG = <int>[];
    final borderB = <int>[];
    void addBorder(int x, int y) {
      final off = (y * width + x) * 4;
      borderR.add(rgba[off]);
      borderG.add(rgba[off + 1]);
      borderB.add(rgba[off + 2]);
    }

    for (int x = 0; x < width; x++) {
      addBorder(x, 0);
      if (height > 1) addBorder(x, height - 1);
    }
    for (int y = 1; y < height - 1; y++) {
      addBorder(0, y);
      if (width > 1) addBorder(width - 1, y);
    }

    borderR.sort();
    borderG.sort();
    borderB.sort();
    final mid = borderR.length ~/ 2;
    final bgR = borderR[mid];
    final bgG = borderG[mid];
    final bgB = borderB[mid];

    const int seedThresholdSq = 50 * 50;
    const int stepThresholdSq = 32 * 32;

    final out = Uint8List.fromList(rgba);
    final visited = Uint8List(totalPixels);
    final queue = Int32List(totalPixels);
    int head = 0;
    int tail = 0;

    bool matchesBg(int idx) {
      final off = idx * 4;
      final dr = out[off] - bgR;
      final dg = out[off + 1] - bgG;
      final db = out[off + 2] - bgB;
      return dr * dr + dg * dg + db * db <= seedThresholdSq;
    }

    void tryEnqueue(int idx) {
      if (visited[idx] == 0 && matchesBg(idx)) {
        visited[idx] = 1;
        queue[tail++] = idx;
      }
    }

    for (int x = 0; x < width; x++) {
      tryEnqueue(x);
      tryEnqueue((height - 1) * width + x);
    }
    for (int y = 1; y < height - 1; y++) {
      tryEnqueue(y * width);
      tryEnqueue(y * width + width - 1);
    }

    while (head < tail) {
      final idx = queue[head++];
      final off = idx * 4;
      final cr = out[off];
      final cg = out[off + 1];
      final cb = out[off + 2];
      out[off + 3] = 0;

      final x = idx % width;
      final y = idx ~/ width;

      void visitNeighbor(int nIdx) {
        if (visited[nIdx] != 0) return;
        final nOff = nIdx * 4;
        final drBg = out[nOff] - bgR;
        final dgBg = out[nOff + 1] - bgG;
        final dbBg = out[nOff + 2] - bgB;
        if (drBg * drBg + dgBg * dgBg + dbBg * dbBg <= seedThresholdSq) {
          final dr = out[nOff] - cr;
          final dg = out[nOff + 1] - cg;
          final db = out[nOff + 2] - cb;
          if (dr * dr + dg * dg + db * db <= stepThresholdSq) {
            visited[nIdx] = 1;
            queue[tail++] = nIdx;
          }
        }
      }

      if (x > 0) visitNeighbor(idx - 1);
      if (x + 1 < width) visitNeighbor(idx + 1);
      if (y > 0) visitNeighbor(idx - width);
      if (y + 1 < height) visitNeighbor(idx + width);
    }

    return out;
  }

  static String nearestPaletteColor(int r, int g, int b) {
    String best = AppColorTokens.palette.first.token;
    int minDist = 1 << 30;
    for (final opt in AppColorTokens.palette) {
      final rgb = int.parse(opt.hex.substring(1), radix: 16);
      final dr = r - ((rgb >> 16) & 0xFF);
      final dg = g - ((rgb >> 8) & 0xFF);
      final db = b - (rgb & 0xFF);
      final dist = dr * dr + dg * dg + db * db;
      if (dist < minDist) {
        minDist = dist;
        best = opt.token;
      }
    }
    return best;
  }

  /// Extracts dominant color (deterministic K-Means k<=3) and foreground bbox category.
  static AiDetectedAttributes analyzeRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final fgR = <int>[];
    final fgG = <int>[];
    final fgB = <int>[];

    int minX = width;
    int maxX = -1;
    int minY = height;
    int maxY = -1;

    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final off = (y * width + x) * 4;
        if (rgba[off + 3] >= 128) {
          fgR.add(rgba[off]);
          fgG.add(rgba[off + 1]);
          fgB.add(rgba[off + 2]);
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }

    if (fgR.length < minForegroundPixels) {
      throw const FormatException('의류 전경을 감지할 수 없습니다. 옷이 잘 보이는 사진을 사용해 주세요.');
    }

    // Deterministic sampling up to 10,000 pixels (seed=42)
    final rng = math.Random(42);
    final List<int> sampleR;
    final List<int> sampleG;
    final List<int> sampleB;
    if (fgR.length > 10000) {
      sampleR = List<int>.filled(10000, 0);
      sampleG = List<int>.filled(10000, 0);
      sampleB = List<int>.filled(10000, 0);
      for (int i = 0; i < 10000; i++) {
        final idx = rng.nextInt(fgR.length);
        sampleR[i] = fgR[idx];
        sampleG[i] = fgG[idx];
        sampleB[i] = fgB[idx];
      }
    } else {
      sampleR = fgR;
      sampleG = fgG;
      sampleB = fgB;
    }

    final uniqueColors = <int>{};
    for (int i = 0; i < sampleR.length && uniqueColors.length < 3; i++) {
      uniqueColors.add((sampleR[i] << 16) | (sampleG[i] << 8) | sampleB[i]);
    }
    final k = math.min(3, uniqueColors.length);

    int bestR;
    int bestG;
    int bestB;

    if (k <= 1) {
      int sumR = 0;
      int sumG = 0;
      int sumB = 0;
      for (int i = 0; i < sampleR.length; i++) {
        sumR += sampleR[i];
        sumG += sampleG[i];
        sumB += sampleB[i];
      }
      bestR = (sumR / sampleR.length).round().clamp(0, 255);
      bestG = (sumG / sampleG.length).round().clamp(0, 255);
      bestB = (sumB / sampleB.length).round().clamp(0, 255);
    } else {
      final kRng = math.Random(42);
      final centersR = List<double>.filled(k, 0);
      final centersG = List<double>.filled(k, 0);
      final centersB = List<double>.filled(k, 0);
      final used = <int>{};
      for (int c = 0; c < k; c++) {
        var idx = kRng.nextInt(sampleR.length);
        int tries = 0;
        while (!used.add(idx) && tries < 10) {
          idx = kRng.nextInt(sampleR.length);
          tries++;
        }
        centersR[c] = sampleR[idx].toDouble();
        centersG[c] = sampleG[idx].toDouble();
        centersB[c] = sampleB[idx].toDouble();
      }

      final labels = Int32List(sampleR.length);
      final counts = Int32List(k);
      final sumsR = List<double>.filled(k, 0);
      final sumsG = List<double>.filled(k, 0);
      final sumsB = List<double>.filled(k, 0);

      for (int iter = 0; iter < 20; iter++) {
        counts.fillRange(0, k, 0);
        sumsR.fillRange(0, k, 0);
        sumsG.fillRange(0, k, 0);
        sumsB.fillRange(0, k, 0);

        for (int i = 0; i < sampleR.length; i++) {
          final pr = sampleR[i].toDouble();
          final pg = sampleG[i].toDouble();
          final pb = sampleB[i].toDouble();
          int bestCluster = 0;
          double minDist = double.infinity;
          for (int c = 0; c < k; c++) {
            final dr = pr - centersR[c];
            final dg = pg - centersG[c];
            final db = pb - centersB[c];
            final d = dr * dr + dg * dg + db * db;
            if (d < minDist) {
              minDist = d;
              bestCluster = c;
            }
          }
          labels[i] = bestCluster;
          counts[bestCluster]++;
          sumsR[bestCluster] += pr;
          sumsG[bestCluster] += pg;
          sumsB[bestCluster] += pb;
        }

        bool converged = true;
        for (int c = 0; c < k; c++) {
          if (counts[c] == 0) continue;
          final nr = sumsR[c] / counts[c];
          final ng = sumsG[c] / counts[c];
          final nb = sumsB[c] / counts[c];
          final dr = nr - centersR[c];
          final dg = ng - centersG[c];
          final db = nb - centersB[c];
          if (math.sqrt(dr * dr + dg * dg + db * db) >= 1.0) {
            converged = false;
          }
          centersR[c] = nr;
          centersG[c] = ng;
          centersB[c] = nb;
        }
        if (converged) break;
      }

      final clusters = <({int count, int r, int g, int b})>[];
      for (int c = 0; c < k; c++) {
        clusters.add((
          count: counts[c],
          r: centersR[c].round().clamp(0, 255),
          g: centersG[c].round().clamp(0, 255),
          b: centersB[c].round().clamp(0, 255),
        ));
      }
      clusters.sort((a, b) {
        final cmp = b.count.compareTo(a.count);
        if (cmp != 0) return cmp;
        final rc = a.r.compareTo(b.r);
        if (rc != 0) return rc;
        final gc = a.g.compareTo(b.g);
        return gc != 0 ? gc : a.b.compareTo(b.b);
      });
      bestR = clusters.first.r;
      bestG = clusters.first.g;
      bestB = clusters.first.b;
    }

    String toHex(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
    final hex = '#${toHex(bestR)}${toHex(bestG)}${toHex(bestB)}';
    final colorName = nearestPaletteColor(bestR, bestG, bestB);

    final bboxW = math.max(1, maxX - minX + 1);
    final bboxH = math.max(1, maxY - minY + 1);
    final ratio = bboxH / bboxW;

    String? category;
    String categorySource = 'unavailable';
    if (ratio >= 0.8 && ratio <= 1.4) {
      category = '상의';
      categorySource = 'heuristic';
    } else if (ratio > 1.6) {
      category = '하의';
      categorySource = 'heuristic';
    }

    return AiDetectedAttributes(
      category: category,
      subCategory: null,
      color: colorName,
      colorHex: hex,
      season: null,
      pattern: null,
      confidence: 0.0,
      categorySource: categorySource,
    );
  }

  /// Segments garment foreground and extracts color/category locally on device.
  Future<AiAnalysisResult> segmentAndTag(
    File file, {
    CancelToken? cancelToken,
  }) async {
    _checkNotCancelled(cancelToken, file.path);
    if (!file.existsSync()) {
      throw const FormatException('이미지 파일을 찾을 수 없습니다.');
    }
    final rawBytes = file.readAsBytesSync();
    if (rawBytes.isEmpty) {
      throw const FormatException('이미지 데이터가 비어 있습니다.');
    }
    if (rawBytes.length > maxFileSizeBytes) {
      throw const FormatException('이미지 파일 크기가 15MB를 초과합니다.');
    }

    Uint8List? cleanPngBytes;
    if (_isAndroid) {
      try {
        cleanPngBytes = await _channel.invokeMethod<Uint8List>(
          'segmentForeground',
          {'path': file.path, 'maxDimension': maxDimension},
        );
      } on MissingPluginException {
        cleanPngBytes = null;
      } on PlatformException {
        cleanPngBytes = null;
      }
      _checkNotCancelled(cancelToken, file.path);
    }

    if (cleanPngBytes != null && cleanPngBytes.isNotEmpty) {
      try {
        final decoded = await decodeRgba(cleanPngBytes);
        _checkNotCancelled(cancelToken, file.path);
        final attrs = analyzeRgba(decoded.rgba, decoded.width, decoded.height);
        return AiAnalysisResult(
          cleanImageBase64: base64Encode(cleanPngBytes),
          cleanPngBytes: cleanPngBytes,
          detectedAttributes: attrs,
        );
      } on FormatException {
        // Fall through to pure-Dart decoding, darkness check, and flood-fill fallback.
        cleanPngBytes = null;
      }
    }

    final decoded = await decodeRgba(rawBytes);
    _checkNotCancelled(cancelToken, file.path);
    if (isTooDarkRgba(decoded.rgba, decoded.width, decoded.height)) {
      throw const FormatException(
        '사진이 너무 어두워 의류를 인식할 수 없습니다. 밝은 곳에서 다시 촬영하거나 원본으로 직접 등록해 주세요.',
      );
    }
    final cleanRgba = removeBackgroundRgba(decoded.rgba, decoded.width, decoded.height);
    final attrs = analyzeRgba(cleanRgba, decoded.width, decoded.height);
    final encodedPng = encodeRgbaPng(cleanRgba, decoded.width, decoded.height);
    return AiAnalysisResult(
      cleanImageBase64: base64Encode(encodedPng),
      cleanPngBytes: encodedPng,
      detectedAttributes: attrs,
    );
  }
}

final onDeviceVisionService = OnDeviceVisionService();
