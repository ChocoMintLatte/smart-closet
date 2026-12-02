import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';

/// Local File Storage Manager for Smart Closet (Hybrid Local-First)
/// Manages saving, reading, and deleting clothing photos inside the app sandbox directory.
class LocalFileManager {
  static final LocalFileManager _defaultInstance = LocalFileManager._init();
  static LocalFileManager? _testInstance;

  static LocalFileManager get instance => _testInstance ?? _defaultInstance;

  @visibleForTesting
  static void setTestInstance(LocalFileManager? testInstance) {
    _testInstance = testInstance;
  }
  static const String clothesDirName = 'clothes';
  final Uuid _uuid = const Uuid();

  Directory? _clothesDirectory;
  String? _docsDirPath;
  final Directory? _documentsDirectory;

  LocalFileManager._init() : _documentsDirectory = null;

  LocalFileManager.inDirectory(Directory directory)
      : _documentsDirectory = directory,
        _docsDirPath = directory.path;

  /// Returns the app documents root directory (or injected test directory).
  Future<Directory> getDocumentsDirectory() async {
    final docsDir =
        _documentsDirectory ?? await getApplicationDocumentsDirectory();
    _docsDirPath = docsDir.path;
    return docsDir;
  }

  /// Clears cached clothes directory handle after directory swaps (e.g. restore).
  void resetCache() {
    _clothesDirectory = null;
  }

  /// Initialize and ensure the clothes storage directory exists in the app sandbox
  Future<Directory> init() async {
    final docsDir =
        _documentsDirectory ?? await getApplicationDocumentsDirectory();
    _docsDirPath = docsDir.path;

    if (_clothesDirectory != null && _clothesDirectory!.existsSync()) {
      return _clothesDirectory!;
    }

    final targetDir = Directory(p.join(docsDir.path, clothesDirName));

    if (!targetDir.existsSync()) {
      targetDir.createSync(recursive: true);
    }

    _clothesDirectory = targetDir;
    return targetDir;
  }

  /// Get the directory path for clothes photos
  Future<String> getClothesDirectoryPath() async {
    final dir = await init();
    return dir.path;
  }

  /// Save original photo from Camera or Gallery into the app sandbox
  /// Returns the relative file path (e.g., 'clothes/orig_12345.jpg')
  Future<String> saveOriginalImage(File sourceFile) async {
    final dir = await init();
    final ext = p.extension(sourceFile.path).isNotEmpty
        ? p.extension(sourceFile.path)
        : '.jpg';
    final id = _uuid.v4().substring(0, 8);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final tempFileName = 'temp_orig_${timestamp}_$id$ext';
    final targetFileName = 'orig_${timestamp}_$id$ext';
    final tempFile = File(p.join(dir.path, tempFileName));
    final targetFile = File(p.join(dir.path, targetFileName));

    try {
      sourceFile.copySync(tempFile.path);
      tempFile.renameSync(targetFile.path);
      return p.posix.join(clothesDirName, targetFileName);
    } catch (e) {
      if (tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Save clean (background-removed) PNG from Base64 string into the app sandbox.
  /// Atomically writes to a temporary file, flushes, closes handle in finally, and renames.
  Future<String> saveCleanImageFromBase64(
    String base64String, {
    bool validatePng = false,
  }) async {
    final dir = await init();
    final Uint8List imageBytes;
    try {
      imageBytes = base64Decode(base64String);
    } catch (e) {
      throw FormatException('Invalid Base64 string: $e');
    }

    if (imageBytes.length > 8 * 1024 * 1024) {
      throw const FormatException('Decoded image size exceeds 8MB');
    }

    if (validatePng) {
      validatePngStructure(imageBytes, maxDimension: 1080);
    }

    final id = _uuid.v4().substring(0, 8);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final tempFileName = 'temp_clean_${timestamp}_$id.png';
    final targetFileName = 'clean_${timestamp}_$id.png';

    final tempFile = File(p.join(dir.path, tempFileName));
    final targetFile = File(p.join(dir.path, targetFileName));

    RandomAccessFile? raf;
    try {
      try {
        raf = tempFile.openSync(mode: FileMode.write);
        raf.writeFromSync(imageBytes);
        raf.flushSync();
      } finally {
        if (raf != null) {
          try {
            raf.closeSync();
          } catch (_) {}
        }
      }

      tempFile.renameSync(targetFile.path);
      return p.posix.join(clothesDirName, targetFileName);
    } catch (e) {
      if (tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Resolve a relative or absolute path to a fully accessible File in the local sandbox
  Future<File?> resolveFile(String? relativeOrFullPath) async {
    await init();
    return resolveFileSync(relativeOrFullPath);
  }

  /// Synchronously resolve file path if docs directory is already cached
  File? resolveFileSync(String? relativeOrFullPath) {
    if (relativeOrFullPath == null || relativeOrFullPath.isEmpty) {
      return null;
    }

    if (_docsDirPath == null) return null;
    final path = p.normalize(p.isAbsolute(relativeOrFullPath)
        ? relativeOrFullPath
        : p.join(_docsDirPath!, relativeOrFullPath));
    final root = p.join(_docsDirPath!, clothesDirName);
    if (!p.isWithin(root, path)) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    // Resolve symlinks too: a path inside clothes/ must not target outside it.
    if (!p.isWithin(Directory(root).resolveSymbolicLinksSync(),
        file.resolveSymbolicLinksSync())) {
      return null;
    }
    return file;
  }

  /// Delete a file from the app sandbox when a clothing item is removed
  Future<bool> deleteImageFile(String? relativeOrFullPath) async {
    if (relativeOrFullPath == null || relativeOrFullPath.isEmpty) {
      return false;
    }

    final file = await resolveFile(relativeOrFullPath);
    if (file != null && file.existsSync()) {
      try {
        file.deleteSync();
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }
}
