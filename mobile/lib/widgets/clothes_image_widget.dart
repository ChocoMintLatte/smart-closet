import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../core/constants/app_colors.dart';
import '../core/storage/local_file_manager.dart';

/// Reusable clothing image widget supporting both local sandbox files and network URLs
class ClothesImageWidget extends StatelessWidget {
  final String? imagePath;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? fallbackIcon;
  final LocalFileManager? fileManager;

  const ClothesImageWidget({
    super.key,
    required this.imagePath,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.placeholder,
    this.fallbackIcon,
    this.fileManager,
  });

  @override
  Widget build(BuildContext context) {
    final path = imagePath;

    if (path == null || path.isEmpty) {
      return _buildFallbackIcon();
    }

    // 1. Network image
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return CachedNetworkImage(
        imageUrl: path,
        width: width,
        height: height,
        fit: fit,
        placeholder: (context, url) =>
            placeholder ?? const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        errorWidget: (context, url, error) => _buildFallbackIcon(),
      );
    }

    final files = fileManager ?? LocalFileManager.instance;

    // 2. Synchronous local file resolution
    final syncFile = files.resolveFileSync(path);
    if (syncFile != null && syncFile.existsSync()) {
      return Image.file(
        syncFile,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _buildFallbackIcon(),
      );
    }

    // 3. Asynchronous fallback resolution
    return FutureBuilder<File?>(
      future: files.resolveFile(path),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return placeholder ??
              const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }

        if (snapshot.hasData && snapshot.data != null && snapshot.data!.existsSync()) {
          return Image.file(
            snapshot.data!,
            width: width,
            height: height,
            fit: fit,
            errorBuilder: (context, error, stackTrace) => _buildFallbackIcon(),
          );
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
