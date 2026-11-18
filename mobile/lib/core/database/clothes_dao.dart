import 'package:sqflite/sqflite.dart';
import '../../models/clothes_item.dart';
import '../constants/app_colors.dart';
import '../storage/local_file_manager.dart';
import 'database_helper.dart';

/// Data Access Object for local clothing items in SQLite (Hybrid Local-First)
/// Manages CRUD operations and coordinates with LocalFileManager for disk cleanup.
class ClothesDao {
  final DatabaseHelper _dbHelper;
  final LocalFileManager _fileManager;

  ClothesDao({
    DatabaseHelper? dbHelper,
    LocalFileManager? fileManager,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _fileManager = fileManager ?? LocalFileManager.instance;

  static const String tableName = 'clothes';

  /// Insert a new clothing item into SQLite
  /// Returns the auto-generated clothes_id.
  Future<int> insert(ClothesItem item) async {
    final db = await _dbHelper.database;
    final map = item.toMap();
    // Exclude clothes_id for auto-increment if <= 0
    if ((map['clothes_id'] as int? ?? 0) <= 0) {
      map.remove('clothes_id');
    }
    return await db.insert(
      tableName,
      map,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  /// Retrieve all clothing items with optional filters (category, season, color)
  Future<List<ClothesItem>> getAll({
    String? category,
    String? season,
    String? color,
  }) async {
    final db = await _dbHelper.database;

    final List<String> whereClauses = [];
    final List<dynamic> whereArgs = [];

    if (category != null && category.isNotEmpty && category != '전체') {
      whereClauses.add('category = ?');
      whereArgs.add(category);
    }

    if (season == '사계절') {
      whereClauses.add('season = ?');
      whereArgs.add(season);
    } else if (season != null && season.isNotEmpty && season != '전체') {
      whereClauses.add('(season LIKE ? OR season = ?)');
      whereArgs.add('%$season%');
      whereArgs.add('사계절');
    }

    if (color != null && color.trim().isNotEmpty) {
      final terms = AppColorTokens.searchTermsFor(color);
      if (terms.isNotEmpty) {
        final subClauses = <String>[];
        for (final term in terms) {
          subClauses.add("color LIKE ? ESCAPE '\\'");
          final escaped = term
              .replaceAll('\\', '\\\\')
              .replaceAll('%', '\\%')
              .replaceAll('_', '\\_');
          whereArgs.add('%$escaped%');
        }
        whereClauses.add('(${subClauses.join(' OR ')})');
      }
    }

    final String? whereString =
        whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;

    final List<Map<String, dynamic>> results = await db.query(
      tableName,
      where: whereString,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
      orderBy: 'created_at DESC, clothes_id DESC',
    );

    return results.map((map) => ClothesItem.fromMap(map)).toList();
  }

  /// Retrieve a single clothing item by its clothes_id
  Future<ClothesItem?> getById(int clothesId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> results = await db.query(
      tableName,
      where: 'clothes_id = ?',
      whereArgs: [clothesId],
      limit: 1,
    );

    if (results.isNotEmpty) {
      return ClothesItem.fromMap(results.first);
    }
    return null;
  }

  /// Update an existing clothing item in SQLite
  Future<int> update(ClothesItem item) async {
    final db = await _dbHelper.database;
    return await db.update(
      tableName,
      item.toMap(),
      where: 'clothes_id = ?',
      whereArgs: [item.clothesId],
    );
  }

  /// Delete a clothing item from SQLite and automatically remove sandbox images from disk
  Future<int> delete(int clothesId) async {
    final db = await _dbHelper.database;

    // Commit the DB change first: a failed delete must never destroy photos.
    ClothesItem? item;
    final affected = await db.transaction((txn) async {
      final rows = await txn
          .query(tableName, where: 'clothes_id = ?', whereArgs: [clothesId]);
      if (rows.isEmpty) return 0;
      item = ClothesItem.fromMap(rows.single);
      return txn
          .delete(tableName, where: 'clothes_id = ?', whereArgs: [clothesId]);
    });
    final failures = <String>[];
    if (item != null) {
      for (final path
          in {item!.imagePath, item!.cleanImagePath}.whereType<String>()) {
        // Preserve images still referenced by another item (e.g. imported data).
        final refs = await db.query(tableName,
            columns: ['clothes_id'],
            where: 'image_path = ? OR clean_image_path = ?',
            whereArgs: [path, path],
            limit: 1);
        if (refs.isNotEmpty) continue;
        try {
          await _fileManager.deleteImageFile(path);
        } catch (_) {
          failures.add(path);
        }
      }
    }
    if (failures.isNotEmpty) throw ImageCleanupException(failures);
    return affected;
  }

  /// Get total count of registered clothes, optionally filtered by category
  Future<int> getCount({String? category}) async {
    final db = await _dbHelper.database;
    String query = 'SELECT COUNT(*) as count FROM $tableName';
    List<dynamic> args = [];

    if (category != null && category.isNotEmpty && category != '전체') {
      query += ' WHERE category = ?';
      args.add(category);
    }

    final result = await db.rawQuery(query, args);
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Get distinct categories currently in use
  Future<List<String>> getDistinctCategories() async {
    final db = await _dbHelper.database;
    final results = await db.rawQuery(
      'SELECT DISTINCT category FROM $tableName ORDER BY category ASC',
    );
    return results
        .map((r) => r['category'] as String?)
        .whereType<String>()
        .toList();
  }
}

final clothesDao = ClothesDao();

/// The record was deleted, but some files could not be removed.
class ImageCleanupException implements Exception {
  final List<String> paths;
  ImageCleanupException(this.paths);
  @override
  String toString() => '의류는 삭제되었지만 일부 사진 파일을 정리하지 못했습니다.';
}
