import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../models/outfit.dart';
import '../../widgets/cloth_card.dart';
import '../database/database_helper.dart';
import 'local_file_manager.dart';
import 'zip_archive.dart';

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);

  @override
  String toString() => message;
}

class BackupManifestSummary {
  final int clothesCount;
  final int outfitsCount;
  final int imageCount;
  final DateTime exportedAt;
  final int dbVersion;

  const BackupManifestSummary({
    required this.clothesCount,
    required this.outfitsCount,
    required this.imageCount,
    required this.exportedAt,
    required this.dbVersion,
  });
}

class BackupExportResult {
  final File file;
  final int byteLength;
  final BackupManifestSummary summary;
  final List<String> missingImagePaths;

  const BackupExportResult({
    required this.file,
    required this.byteLength,
    required this.summary,
    required this.missingImagePaths,
  });
}

class BackupRestoreResult {
  final int clothesCount;
  final int outfitsCount;
  final int restoredImageCount;
  final List<String> missingImagePaths;

  const BackupRestoreResult({
    required this.clothesCount,
    required this.outfitsCount,
    required this.restoredImageCount,
    required this.missingImagePaths,
  });
}

/// Manages atomic local ZIP backup & restore of SQLite records + sandbox clothing images.
class LocalBackupManager {
  static final LocalBackupManager instance = LocalBackupManager();

  static const String manifestFileName = 'manifest.json';
  static const String backupDirName = 'backups';
  static const int formatVersion = 1;

  final DatabaseHelper _dbHelper;
  final LocalFileManager _fileManager;
  final Directory? _backupDirOverride;
  final DateTime Function() _clock;

  LocalBackupManager({
    DatabaseHelper? dbHelper,
    LocalFileManager? fileManager,
    Directory? backupDir,
    DateTime Function()? clock,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _fileManager = fileManager ?? LocalFileManager.instance,
        _backupDirOverride = backupDir,
        _clock = clock ?? DateTime.now;

  Future<Directory> getBackupDirectory() async {
    final override = _backupDirOverride;
    if (override != null) {
      if (!override.existsSync()) {
        override.createSync(recursive: true);
      }
      return override;
    }
    final docsDir = await _fileManager.getDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, backupDirName));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<List<File>> listBackups() async {
    final dir = await getBackupDirectory();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.extension(f.path).toLowerCase() == '.zip' && !p.basename(f.path).startsWith('temp_'))
        .toList();
    files.sort((a, b) {
      final timeCmp = b.statSync().modified.compareTo(a.statSync().modified);
      return timeCmp != 0 ? timeCmp : b.path.compareTo(a.path);
    });
    return files;
  }

  String? _normalizeClothesArchivePath(String? rawPath, {required bool allowNull}) {
    if (rawPath == null || rawPath.trim().isEmpty) {
      if (allowNull) return null;
      throw const BackupException('백업 데이터에 비어 있는 이미지 경로가 있습니다.');
    }
    final trimmed = rawPath.trim();
    if (trimmed.contains('\x00') || trimmed.contains('..')) {
      throw const BackupException('안전하지 않은 이미지 경로가 포함되어 있습니다.');
    }
    final baseName = p.basename(trimmed.replaceAll('\\', '/'));
    if (baseName.isEmpty || baseName == '.' || baseName == '..') {
      throw const BackupException('유효하지 않은 이미지 파일명입니다.');
    }
    return '${LocalFileManager.clothesDirName}/$baseName';
  }

  String _formatTimestamp(DateTime dt) {
    final l = dt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}${two(l.month)}${two(l.day)}_${two(l.hour)}${two(l.minute)}${two(l.second)}';
  }

  Future<BackupExportResult> exportBackup({String? destinationPath}) async {
    final db = await _dbHelper.database;
    await _fileManager.init();
    final exportedAt = _clock().toUtc();

    final snapshot = await db.transaction((txn) async {
      final clothes = await txn.query('clothes', orderBy: 'clothes_id ASC');
      final outfits = await txn.query('outfits', orderBy: 'outfit_id ASC');
      final outfitClothes = await txn.query(
        'outfit_clothes',
        orderBy: 'outfit_id ASC, clothes_id ASC',
      );
      final outfitWeather = await txn.query(
        'outfit_weather',
        orderBy: 'weather_id ASC',
      );
      return (
        clothes: clothes,
        outfits: outfits,
        outfitClothes: outfitClothes,
        outfitWeather: outfitWeather,
      );
    });

    final entries = <ZipArchiveEntry>[];
    final addedImages = <String>{};
    final missingImagePaths = <String>[];
    final normalizedClothes = <Map<String, dynamic>>[];

    for (final row in snapshot.clothes) {
      final copy = Map<String, dynamic>.from(row);
      for (final field in const ['image_path', 'clean_image_path']) {
        final rawPath = copy[field] as String?;
        if (rawPath == null || rawPath.trim().isEmpty) {
          copy[field] = null;
          continue;
        }
        final resolved = await _fileManager.resolveFile(rawPath);
        final baseName = p.basename(rawPath.replaceAll('\\', '/'));
        final archiveName = '${LocalFileManager.clothesDirName}/$baseName';
        copy[field] = archiveName;

        if (resolved != null && resolved.existsSync()) {
          if (addedImages.add(archiveName)) {
            entries.add(
              ZipArchiveEntry(
                name: archiveName,
                bytes: Uint8List.fromList(resolved.readAsBytesSync()),
              ),
            );
          }
        } else if (!missingImagePaths.contains(rawPath)) {
          missingImagePaths.add(rawPath);
        }
      }
      normalizedClothes.add(copy);
    }

    final manifest = <String, dynamic>{
      'format_version': formatVersion,
      'db_version': DatabaseHelper.dbVersion,
      'exported_at': exportedAt.toIso8601String(),
      'counts': {
        'clothes': normalizedClothes.length,
        'outfits': snapshot.outfits.length,
        'outfit_clothes': snapshot.outfitClothes.length,
        'outfit_weather': snapshot.outfitWeather.length,
        'images': entries.length,
      },
      'tables': {
        'clothes': normalizedClothes,
        'outfits': snapshot.outfits.map((r) => Map<String, dynamic>.from(r)).toList(),
        'outfit_clothes':
            snapshot.outfitClothes.map((r) => Map<String, dynamic>.from(r)).toList(),
        'outfit_weather':
            snapshot.outfitWeather.map((r) => Map<String, dynamic>.from(r)).toList(),
      },
    };

    final manifestBytes = Uint8List.fromList(utf8.encode(jsonEncode(manifest)));
    final zipBytes = ZipArchive.encode([
      ZipArchiveEntry(name: manifestFileName, bytes: manifestBytes),
      ...entries,
    ]);

    final targetFile = destinationPath != null
        ? File(destinationPath)
        : File(
            p.join(
              (await getBackupDirectory()).path,
              'smart_closet_backup_${_formatTimestamp(exportedAt)}.zip',
            ),
          );
    if (!targetFile.parent.existsSync()) {
      targetFile.parent.createSync(recursive: true);
    }

    final tempFile = File(
      p.join(
        targetFile.parent.path,
        'temp_${exportedAt.microsecondsSinceEpoch}_${p.basename(targetFile.path)}',
      ),
    );

    RandomAccessFile? raf;
    try {
      try {
        raf = tempFile.openSync(mode: FileMode.write);
        raf.writeFromSync(zipBytes);
        raf.flushSync();
      } finally {
        if (raf != null) {
          try {
            raf.closeSync();
          } catch (_) {}
        }
      }
      if (targetFile.existsSync()) {
        targetFile.deleteSync();
      }
      tempFile.renameSync(targetFile.path);
    } catch (e) {
      if (tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {}
      }
      throw BackupException('백업 파일을 저장하지 못했습니다: $e');
    }

    return BackupExportResult(
      file: targetFile,
      byteLength: zipBytes.length,
      summary: BackupManifestSummary(
        clothesCount: normalizedClothes.length,
        outfitsCount: snapshot.outfits.length,
        imageCount: entries.length,
        exportedAt: exportedAt,
        dbVersion: DatabaseHelper.dbVersion,
      ),
      missingImagePaths: missingImagePaths,
    );
  }

  ({
    BackupManifestSummary summary,
    List<Map<String, dynamic>> clothes,
    List<Map<String, dynamic>> outfits,
    List<Map<String, dynamic>> outfitClothes,
    List<Map<String, dynamic>> outfitWeather,
    Map<String, Uint8List> imagesByName,
  }) _parseAndValidateZip(Uint8List rawBytes) {
    final List<ZipArchiveEntry> entries;
    try {
      entries = ZipArchive.decode(rawBytes);
    } on FormatException catch (e) {
      throw BackupException('손상되었거나 올바르지 않은 백업 파일입니다: ${e.message}');
    }

    ZipArchiveEntry? manifestEntry;
    final imagesByName = <String, Uint8List>{};
    for (final entry in entries) {
      if (entry.name == manifestFileName) {
        manifestEntry = entry;
      } else if (entry.name.startsWith('${LocalFileManager.clothesDirName}/')) {
        final normalized = _normalizeClothesArchivePath(entry.name, allowNull: false)!;
        imagesByName[normalized] = entry.bytes;
      }
    }

    if (manifestEntry == null) {
      throw const BackupException('백업 파일에 manifest.json이 없습니다.');
    }

    final dynamic decodedJson;
    try {
      decodedJson = jsonDecode(utf8.decode(manifestEntry.bytes));
    } catch (_) {
      throw const BackupException('백업 메타데이터(JSON) 형식이 올바르지 않습니다.');
    }
    if (decodedJson is! Map<String, dynamic>) {
      throw const BackupException('백업 메타데이터 루트 형식이 올바르지 않습니다.');
    }
    if (decodedJson['format_version'] != formatVersion) {
      throw const BackupException('지원하지 않는 백업 포맷 버전입니다.');
    }
    final dbVersion = (decodedJson['db_version'] as num?)?.toInt();
    if (dbVersion == null || dbVersion < 1 || dbVersion > DatabaseHelper.dbVersion) {
      throw const BackupException('지원하지 않는 백업 DB 버전입니다.');
    }
    final exportedAtRaw = decodedJson['exported_at'];
    final exportedAt = exportedAtRaw is String ? DateTime.tryParse(exportedAtRaw)?.toUtc() : null;
    if (exportedAt == null) {
      throw const BackupException('백업 생성 시각이 올바르지 않습니다.');
    }

    final tables = decodedJson['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const BackupException('백업 테이블 데이터가 누락되었습니다.');
    }

    List<Map<String, dynamic>> asRowList(String key) {
      final raw = tables[key];
      if (raw is! List) {
        throw BackupException('백업 $key 테이블 형식이 올바르지 않습니다.');
      }
      return raw.map((e) {
        if (e is! Map<String, dynamic>) {
          throw BackupException('백업 $key 레코드 형식이 올바르지 않습니다.');
        }
        return Map<String, dynamic>.from(e);
      }).toList();
    }

    final clothesRows = asRowList('clothes');
    final outfitRows = asRowList('outfits');
    final outfitClothesRows = asRowList('outfit_clothes');
    final outfitWeatherRows = asRowList('outfit_weather');

    final clothesIds = <int>{};
    final validatedClothes = <Map<String, dynamic>>[];
    for (final row in clothesRows) {
      final id = row['clothes_id'];
      final category = row['category'];
      final createdAt = row['created_at'];
      if (id is! int || id <= 0 || !clothesIds.add(id)) {
        throw const BackupException('의류 ID 데이터가 올바르지 않습니다.');
      }
      if (category is! String || category.trim().isEmpty) {
        throw const BackupException('의류 카테고리 데이터가 비어 있습니다.');
      }
      if (createdAt is! String || DateTime.tryParse(createdAt) == null) {
        throw const BackupException('의류 등록 시각 형식이 올바르지 않습니다.');
      }
      final origPath = _normalizeClothesArchivePath(row['image_path'] as String?, allowNull: false)!;
      final cleanPath =
          _normalizeClothesArchivePath(row['clean_image_path'] as String?, allowNull: true);

      validatedClothes.add({
        'clothes_id': id,
        'image_path': origPath,
        'clean_image_path': cleanPath,
        'category': category.trim(),
        'sub_category': row['sub_category'],
        'color': row['color'],
        'color_hex': row['color_hex'],
        'season': row['season'],
        'material': row['material'],
        'pattern': row['pattern'],
        'style_tags': row['style_tags'],
        'created_at': createdAt,
      });
    }

    final outfitIds = <int>{};
    final validatedOutfits = <Map<String, dynamic>>[];
    for (final row in outfitRows) {
      final id = row['outfit_id'];
      final name = row['name'];
      final rating = (row['rating'] as num?)?.toInt() ?? 5;
      final createdAt = row['created_at'];
      if (id is! int || id <= 0 || !outfitIds.add(id)) {
        throw const BackupException('코디 ID 데이터가 올바르지 않습니다.');
      }
      if (name is! String || name.trim().isEmpty) {
        throw const BackupException('코디 이름 데이터가 비어 있습니다.');
      }
      if (rating < 1 || rating > 5) {
        throw const BackupException('코디 만족도 범위가 올바르지 않습니다.');
      }
      if (createdAt is! String || DateTime.tryParse(createdAt) == null) {
        throw const BackupException('코디 생성 시각 형식이 올바르지 않습니다.');
      }
      validatedOutfits.add({
        'outfit_id': id,
        'name': name.trim(),
        'description': row['description'],
        'rating': rating,
        'created_at': createdAt,
      });
    }

    final ocPairs = <String>{};
    final validatedOutfitClothes = <Map<String, dynamic>>[];
    for (final row in outfitClothesRows) {
      final outfitId = row['outfit_id'];
      final clothesId = row['clothes_id'];
      if (outfitId is! int || !outfitIds.contains(outfitId)) {
        throw const BackupException('존재하지 않는 코디를 참조하는 매핑이 있습니다.');
      }
      if (clothesId is! int || !clothesIds.contains(clothesId)) {
        throw const BackupException('존재하지 않는 의류를 참조하는 매핑이 있습니다.');
      }
      if (!ocPairs.add('$outfitId:$clothesId')) {
        throw const BackupException('중복된 코디-의류 매핑이 포함되어 있습니다.');
      }
      final parsedRole = OutfitItemInput.parseLayerRoleSpec(row['layer_role'] as String?);
      validatedOutfitClothes.add({
        'outfit_id': outfitId,
        'clothes_id': clothesId,
        'layer_role': OutfitItemInput.encodeLayerRoleSpec(
          role: parsedRole.role,
          posX: parsedRole.posX,
          posY: parsedRole.posY,
          scale: parsedRole.scale,
          rotation: parsedRole.rotation,
        ),
        'z_index': (row['z_index'] as num?)?.toInt() ?? 0,
      });
    }

    final weatherOutfitIds = <int>{};
    final validatedWeather = <Map<String, dynamic>>[];
    for (final row in outfitWeatherRows) {
      final outfitId = row['outfit_id'];
      final temp = (row['temperature'] as num?)?.toDouble();
      final feels = (row['feels_like'] as num?)?.toDouble();
      final condition = row['weather_condition'];
      final recordedDate = row['recorded_date'];
      final createdAt = row['created_at'];
      if (outfitId is! int || !outfitIds.contains(outfitId) || !weatherOutfitIds.add(outfitId)) {
        throw const BackupException('코디 날씨 스냅샷 매핑이 올바르지 않습니다.');
      }
      if (temp == null ||
          !temp.isFinite ||
          temp < -60.0 ||
          temp > 65.0 ||
          feels == null ||
          !feels.isFinite ||
          feels < -80.0 ||
          feels > 80.0) {
        throw const BackupException('날씨 기온 데이터가 유효하지 않습니다.');
      }
      if (condition is! String || condition.trim().isEmpty) {
        throw const BackupException('날씨 상태 데이터가 비어 있습니다.');
      }
      if (recordedDate is! String || recordedDate.trim().isEmpty) {
        throw const BackupException('날씨 기록 일자가 비어 있습니다.');
      }
      if (createdAt is! String || DateTime.tryParse(createdAt) == null) {
        throw const BackupException('날씨 기록 시각 형식이 올바르지 않습니다.');
      }
      final weatherId = row['weather_id'];
      validatedWeather.add({
        if (weatherId is int && weatherId > 0) 'weather_id': weatherId,
        'outfit_id': outfitId,
        'temperature': temp,
        'feels_like': feels,
        'weather_condition': condition.trim(),
        'humidity': (row['humidity'] as num?)?.toInt(),
        'wind_speed': (row['wind_speed'] as num?)?.toDouble(),
        'recorded_date': recordedDate.trim(),
        'created_at': createdAt,
      });
    }

    return (
      summary: BackupManifestSummary(
        clothesCount: validatedClothes.length,
        outfitsCount: validatedOutfits.length,
        imageCount: imagesByName.length,
        exportedAt: exportedAt,
        dbVersion: dbVersion,
      ),
      clothes: validatedClothes,
      outfits: validatedOutfits,
      outfitClothes: validatedOutfitClothes,
      outfitWeather: validatedWeather,
      imagesByName: imagesByName,
    );
  }

  Future<BackupManifestSummary> inspectBackup(File zipFile) async {
    if (!zipFile.existsSync()) {
      throw const BackupException('백업 파일을 찾을 수 없습니다.');
    }
    final bytes = zipFile.readAsBytesSync();
    return _parseAndValidateZip(bytes).summary;
  }

  Future<BackupRestoreResult> restoreBackup(File zipFile) async {
    if (!zipFile.existsSync()) {
      throw const BackupException('복원할 백업 파일을 찾을 수 없습니다.');
    }
    final rawBytes = zipFile.readAsBytesSync();
    final parsed = _parseAndValidateZip(rawBytes);

    final docsDir = await _fileManager.getDocumentsDirectory();
    final stamp = _clock().toUtc().microsecondsSinceEpoch;
    final clothesDir = Directory(p.join(docsDir.path, LocalFileManager.clothesDirName));
    final stagingDir = Directory(p.join(docsDir.path, 'clothes_restore_staging_$stamp'));
    final prevDir = Directory(p.join(docsDir.path, 'clothes_prev_$stamp'));

    final missingImagePaths = <String>[];
    for (final row in parsed.clothes) {
      for (final field in const ['image_path', 'clean_image_path']) {
        final path = row[field] as String?;
        if (path != null && !parsed.imagesByName.containsKey(path)) {
          missingImagePaths.add(path);
        }
      }
    }

    try {
      stagingDir.createSync(recursive: true);
      for (final entry in parsed.imagesByName.entries) {
        final fileName = p.basename(entry.key);
        final outFile = File(p.join(stagingDir.path, fileName));
        final raf = outFile.openSync(mode: FileMode.write);
        try {
          raf.writeFromSync(entry.value);
          raf.flushSync();
        } finally {
          raf.closeSync();
        }
      }
    } catch (e) {
      if (stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      throw BackupException('복원 이미지 준비에 실패했습니다: $e');
    }

    // Swap sandbox clothes directory safely before DB commit so rollback restores old files too.
    var movedPrev = false;
    try {
      if (clothesDir.existsSync()) {
        clothesDir.renameSync(prevDir.path);
        movedPrev = true;
      }
      stagingDir.renameSync(clothesDir.path);

      final db = await _dbHelper.database;
      await db.transaction((txn) async {
        await txn.delete('outfit_weather');
        await txn.delete('outfit_clothes');
        await txn.delete('outfits');
        await txn.delete('clothes');

        final seqTable = await txn.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='sqlite_sequence'",
        );
        if (seqTable.isNotEmpty) {
          await txn.delete('sqlite_sequence');
        }

        for (final row in parsed.clothes) {
          await txn.insert('clothes', row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
        for (final row in parsed.outfits) {
          await txn.insert('outfits', row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
        for (final row in parsed.outfitClothes) {
          await txn.insert('outfit_clothes', row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
        for (final row in parsed.outfitWeather) {
          await txn.insert('outfit_weather', row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
      });
    } catch (e) {
      // Restore previous clothes directory if swap already happened.
      try {
        if (movedPrev && prevDir.existsSync()) {
          if (clothesDir.existsSync()) {
            clothesDir.deleteSync(recursive: true);
          }
          prevDir.renameSync(clothesDir.path);
        }
      } catch (_) {}
      if (stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      if (e is BackupException) rethrow;
      throw BackupException('백업 복원 중 오류가 발생하여 기존 데이터를 유지했습니다: $e');
    }

    if (prevDir.existsSync()) {
      try {
        prevDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    _fileManager.resetCache();
    await _fileManager.init();
    ClothCard.clearAspectRatioCache();
    try {
      if (WidgetsBinding.instance is PaintingBinding) {
        PaintingBinding.instance.imageCache.clear();
      }
    } catch (_) {}

    return BackupRestoreResult(
      clothesCount: parsed.clothes.length,
      outfitsCount: parsed.outfits.length,
      restoredImageCount: parsed.imagesByName.length,
      missingImagePaths: missingImagePaths,
    );
  }
}
