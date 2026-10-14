import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Local File Storage Manager for Smart Closet (Hybrid Local-First)
/// Manages saving, reading, and deleting clothing photos inside the app sandbox directory.
class LocalFileManager {
  static final LocalFileManager instance = LocalFileManager._init();
  static const String clothesDirName = 'clothes';
  final Uuid _uuid = const Uuid();

  Directory? _clothesDirectory;
  String? _docsDirPath;
  final Directory? _documentsDirectory;

  LocalFileManager._init() : _documentsDirectory = null;

  LocalFileManager.inDirectory(Directory directory)
      : _documentsDirectory = directory;

  /// Initialize and ensure the clothes storage directory exists in the app sandbox
  Future<Directory> init() async {
    final docsDir =
        _documentsDirectory ?? await getApplicationDocumentsDirectory();
    _docsDirPath = docsDir.path;

    if (_clothesDirectory != null && await _clothesDirectory!.exists()) {
      return _clothesDirectory!;
    }

    final targetDir = Directory(p.join(docsDir.path, clothesDirName));

    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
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
    final fileName =
        'orig_${DateTime.now().millisecondsSinceEpoch}_${_uuid.v4().substring(0, 8)}$ext';
    final destinationPath = p.join(dir.path, fileName);

    await sourceFile.copy(destinationPath);
    return p.join(clothesDirName, fileName);
  }

  /// Save clean (background-removed) PNG from Base64 string into the app sandbox
  /// Returns the relative file path (e.g., 'clothes/clean_12345.png')
  Future<String> saveCleanImageFromBase64(String base64String) async {
    final dir = await init();
    final Uint8List imageBytes = base64Decode(base64String);
    final fileName =
        'clean_${DateTime.now().millisecondsSinceEpoch}_${_uuid.v4().substring(0, 8)}.png';
    final destinationFile = File(p.join(dir.path, fileName));

    await destinationFile.writeAsBytes(imageBytes);
    return p.join(clothesDirName, fileName);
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
    if (file != null) {
      await file.delete();
      return true;
    }
    return false;
  }
}
