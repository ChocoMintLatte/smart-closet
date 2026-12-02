import 'dart:io';
import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/storage/local_file_manager.dart';

/// Reusable clothing image widget supporting both local sandbox files and network URLs
class ClothesImageWidget extends StatelessWidget {
  final String? imagePath;
  final BoxFit fit;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final double maxCacheDimension;
  final Widget? placeholder;
  final Widget? fallbackIcon;
  final LocalFileManager? fileManager;

  const ClothesImageWidget({
    super.key,
    required this.imagePath,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.cacheWidth,
    this.maxCacheDimension = 480.0,
    this.placeholder,
    this.fallbackIcon,
    this.fileManager,
  });

  int _resolveCacheWidth(BuildContext context, double? availableWidth) {
    if (cacheWidth != null) {
      return cacheWidth!.clamp(64, 1080);
    }
    final logicalWidth = width ??
        ((availableWidth != null &&
                availableWidth.isFinite &&
                availableWidth > 0)
            ? availableWidth
            : maxCacheDimension);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    return (logicalWidth.clamp(48.0, maxCacheDimension) * dpr)
        .round()
        .clamp(64, 1080);
  }

  Widget _buildBounded(Widget Function(int resolvedCacheWidth) builder) {
    if (cacheWidth != null || width != null) {
      return Builder(
        builder: (context) => builder(_resolveCacheWidth(context, width)),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) =>
          builder(_resolveCacheWidth(context, constraints.maxWidth)),
    );
  }

  Widget _buildFileImage(File file) {
    return _buildBounded(
      (resolvedWidth) => Image.file(
        file,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: resolvedWidth,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stackTrace) => _buildFallbackIcon(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = imagePath;

    if (path == null || path.isEmpty) {
      return _buildFallbackIcon();
    }

    // 1. Network image
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return _buildBounded(
        (resolvedWidth) => Image.network(
          path,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: resolvedWidth,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          loadingBuilder: (context, child, progress) =>
              progress == null
                  ? child
                  : (placeholder ??
                      const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )),
          errorBuilder: (context, error, stackTrace) => _buildFallbackIcon(),
        ),
      );
    }

    final files = fileManager ?? LocalFileManager.instance;

    // 2. Synchronous local file resolution
    final syncFile = files.resolveFileSync(path);
    if (syncFile != null && syncFile.existsSync()) {
      return _buildFileImage(syncFile);
    }

    // 3. Asynchronous fallback resolution
    return FutureBuilder<File?>(
      future: files.resolveFile(path),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return placeholder ??
              const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }

        if (snapshot.hasData &&
            snapshot.data != null &&
            snapshot.data!.existsSync()) {
          return _buildFileImage(snapshot.data!);
        }

        return _buildFallbackIcon();
      },
    );
  }

  Widget _buildFallbackIcon() {
    return fallbackIcon ??
        const Center(
          child: Icon(
            Icons.checkroom_rounded,
            size: 40,
            color: AppColors.textMuted,
          ),
        );
  }
}
