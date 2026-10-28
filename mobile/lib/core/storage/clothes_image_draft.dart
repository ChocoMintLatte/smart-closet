import 'dart:io';
import 'local_file_manager.dart';

/// Owns photos until the clothing record is committed to SQLite.
/// Results arriving after navigation or replacement are deleted instead of becoming orphans.
class ClothesImageDraft {
  final LocalFileManager files;
  final Set<String> _paths = {};
  bool _disposed = false;
  ClothesImageDraft(this.files);

  bool get isDisposed => _disposed;
  Set<String> get trackedPaths => Set.unmodifiable(_paths);

  Future<String?> _track(Future<String> pending) async {
    final path = await pending;
    if (_disposed) {
      await files.deleteImageFile(path);
      return null;
    }
    _paths.add(path);
    return path;
  }

  Future<String?> saveOriginal(File source) =>
      _track(files.saveOriginalImage(source));

  Future<String?> saveClean(String base64, {bool validatePng = false}) =>
      _track(files.saveCleanImageFromBase64(base64, validatePng: validatePng));

  void commit() => _paths.clear();

  Future<void> remove(String path) async {
    if (_paths.remove(path)) {
      await files.deleteImageFile(path);
    }
  }

  Future<void> clear() async {
    for (final path in _paths.toList()) {
      await files.deleteImageFile(path);
      _paths.remove(path);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await clear();
  }
}
