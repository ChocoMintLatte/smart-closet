import 'package:sqflite/sqflite.dart';
import '../../models/clothes_item.dart';
import '../../models/outfit.dart';
import '../../models/weather_data.dart';
import 'database_helper.dart';

class OutfitValidationException implements Exception {
  final String message;
  const OutfitValidationException(this.message);

  @override
  String toString() => message;
}

/// Data Access Object for local OOTD outfits, clothes mappings, and weather snapshots in SQLite.
class OutfitDao {
  final DatabaseHelper _dbHelper;
  final DateTime Function() _clock;

  OutfitDao({
    DatabaseHelper? dbHelper,
    DateTime Function()? clock,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _clock = clock ?? DateTime.now;

  static const String outfitsTable = 'outfits';
  static const String outfitClothesTable = 'outfit_clothes';
  static const String outfitWeatherTable = 'outfit_weather';
  static const String clothesTable = 'clothes';

  static void _validateCommonInputs({
    required String name,
    required int rating,
    List<OutfitItemInput>? items,
    OutfitWeatherInfo? weather,
    required DateTime referenceNow,
  }) {
    if (name.trim().isEmpty) {
      throw const OutfitValidationException('코디 이름을 입력해 주세요.');
    }
    if (rating < 1 || rating > 5) {
      throw const OutfitValidationException('만족도는 1~5점 사이여야 합니다.');
    }
    if (items != null) {
      if (items.isEmpty) {
        throw const OutfitValidationException('최소 1개 이상의 의류를 선택해 주세요.');
      }
      final seenIds = <int>{};
      for (final item in items) {
        if (item.clothesId <= 0) {
          throw const OutfitValidationException('유효하지 않은 의류 ID가 포함되어 있습니다.');
        }
        if (!seenIds.add(item.clothesId)) {
          throw const OutfitValidationException('중복된 의류는 하나의 코디에 함께 추가할 수 없습니다.');
        }
      }
    }
    if (weather != null) {
      if (!weather.temperature.isFinite || !weather.feelsLike.isFinite) {
        throw const OutfitValidationException('날씨 기온 정보가 유효하지 않습니다.');
      }
      if (weather.weatherCondition.trim().isEmpty) {
        throw const OutfitValidationException('날씨 상태 정보가 비어 있습니다.');
      }
      if (weather.windSpeed != null &&
          (!weather.windSpeed!.isFinite || weather.windSpeed! < 0)) {
        throw const OutfitValidationException('풍속 정보가 유효하지 않습니다.');
      }
      if (weather.humidity != null &&
          (weather.humidity! < 0 || weather.humidity! > 100)) {
        throw const OutfitValidationException('습도 정보가 유효하지 않습니다.');
      }
      final todayLocal = OutfitWeatherInfo.formatLocalDate(referenceNow);
      if (weather.recordedDate != null &&
          weather.recordedDate!.trim().isNotEmpty &&
          weather.recordedDate!.trim() != todayLocal) {
        throw const OutfitValidationException(
          '현재 날씨는 오늘 착용 기록에만 저장할 수 있습니다.',
        );
      }
    }
  }

  Future<void> _verifyClothesExist(
    DatabaseExecutor txn,
    List<OutfitItemInput> items,
  ) async {
    final ids = items.map((e) => e.clothesId).toList();
    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = await txn.rawQuery(
      'SELECT clothes_id FROM $clothesTable WHERE clothes_id IN ($placeholders)',
      ids,
    );
    if (rows.length != ids.length) {
      throw const OutfitValidationException('존재하지 않는 의류가 포함되어 있습니다.');
    }
  }

  /// Atomically inserts an outfit, its clothing mappings, and an optional weather snapshot.
  /// If [weather] is null ("날씨 없이 저장"), no row is created in `outfit_weather`.
  /// Rolls back completely if any validation or table write fails.
  Future<int> insertOutfit({
    required String name,
    String? description,
    int rating = 5,
    required List<OutfitItemInput> items,
    OutfitWeatherInfo? weather,
    DateTime? now,
  }) async {
    final currentNow = now ?? _clock();
    _validateCommonInputs(
      name: name,
      rating: rating,
      items: items,
      weather: weather,
      referenceNow: currentNow,
    );

    final utcNowIso = currentNow.toUtc().toIso8601String();
    final localDateStr = OutfitWeatherInfo.formatLocalDate(currentNow);
    final trimmedName = name.trim();
    final trimmedDesc =
        (description != null && description.trim().isNotEmpty)
            ? description.trim()
            : null;

    final db = await _dbHelper.database;
    return await db.transaction((txn) async {
      await _verifyClothesExist(txn, items);

      final outfitId = await txn.insert(
        outfitsTable,
        {
          'name': trimmedName,
          'description': trimmedDesc,
          'rating': rating,
          'created_at': utcNowIso,
        },
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      for (final item in items) {
        await txn.insert(
          outfitClothesTable,
          item.toMap(outfitId: outfitId),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }

      if (weather != null) {
        // Copy snapshot values so later weather refreshes cannot mutate archived rows
        final snapshot = OutfitWeatherInfo(
          temperature: weather.temperature,
          feelsLike: weather.feelsLike,
          weatherCondition: weather.weatherCondition.trim(),
          humidity: weather.humidity,
          windSpeed: weather.windSpeed,
          recordedDate: localDateStr,
          createdAt: currentNow.toUtc(),
        );
        await txn.insert(
          outfitWeatherTable,
          snapshot.toMap(outfitId: outfitId, now: currentNow),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }

      return outfitId;
    });
  }

  /// Atomically updates an outfit's metadata and (optionally) its clothing mappings.
  /// Preserves the original `outfit_weather` snapshot untouched.
  Future<int> updateOutfit({
    required int outfitId,
    required String name,
    String? description,
    required int rating,
    List<OutfitItemInput>? items,
  }) async {
    final currentNow = _clock();
    _validateCommonInputs(
      name: name,
      rating: rating,
      items: items,
      weather: null,
      referenceNow: currentNow,
    );

    final trimmedName = name.trim();
    final trimmedDesc =
        (description != null && description.trim().isNotEmpty)
            ? description.trim()
            : null;

    final db = await _dbHelper.database;
    return await db.transaction((txn) async {
      final existing = await txn.query(
        outfitsTable,
        columns: ['outfit_id'],
        where: 'outfit_id = ?',
        whereArgs: [outfitId],
        limit: 1,
      );
      if (existing.isEmpty) {
        return 0;
      }

      if (items != null) {
        await _verifyClothesExist(txn, items);
        await txn.delete(
          outfitClothesTable,
          where: 'outfit_id = ?',
          whereArgs: [outfitId],
        );
        for (final item in items) {
          await txn.insert(
            outfitClothesTable,
            item.toMap(outfitId: outfitId),
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        }
      }

      return await txn.update(
        outfitsTable,
        {
          'name': trimmedName,
          'description': trimmedDesc,
          'rating': rating,
        },
        where: 'outfit_id = ?',
        whereArgs: [outfitId],
      );
    });
  }

  /// Deletes an outfit by [outfitId].
  /// Foreign key `ON DELETE CASCADE` removes `outfit_clothes` and `outfit_weather` rows
  /// while preserving all `clothes` rows and sandbox image files.
  Future<int> deleteOutfit(int outfitId) async {
    final db = await _dbHelper.database;
    return await db.delete(
      outfitsTable,
      where: 'outfit_id = ?',
      whereArgs: [outfitId],
    );
  }

  /// Retrieves a single outfit with its items and optional weather snapshot.
  Future<Outfit?> getOutfitById(int outfitId) async {
    final db = await _dbHelper.database;
    final outfitRows = await db.query(
      outfitsTable,
      where: 'outfit_id = ?',
      whereArgs: [outfitId],
      limit: 1,
    );
    if (outfitRows.isEmpty) return null;
    final hydrated = await _hydrateOutfits(db, outfitRows);
    return hydrated.isNotEmpty ? hydrated.first : null;
  }

  /// Retrieves all outfits ordered by `created_at DESC, outfit_id DESC`.
  /// Includes outfits saved without weather and outfits whose clothes were later deleted.
  Future<List<Outfit>> getAllOutfits() async {
    final db = await _dbHelper.database;
    final outfitRows = await db.query(
      outfitsTable,
      orderBy: 'created_at DESC, outfit_id DESC',
    );
    return _hydrateOutfits(db, outfitRows);
  }

  /// Retrieves past outfits recorded within `[temperature - tolerance, temperature + tolerance]` (inclusive).
  /// Excludes outfits without a weather snapshot.
  /// Supports optional [weatherCondition] filter (`Clear`, `Clouds`, `Rain`, `Snow`, etc.).
  /// Ordered deterministically by `outfits.rating DESC, outfits.created_at DESC, outfits.outfit_id DESC`.
  Future<List<Outfit>> getOutfitsByTemperature({
    required double temperature,
    double tolerance = 3.5,
    String? weatherCondition,
  }) async {
    if (!temperature.isFinite || !tolerance.isFinite || tolerance < 0) {
      throw const OutfitValidationException('기온 검색 범위가 유효하지 않습니다.');
    }

    final minTemp = temperature - tolerance;
    final maxTemp = temperature + tolerance;

    final db = await _dbHelper.database;
    final args = <dynamic>[minTemp, maxTemp];
    final conditionClause = StringBuffer();

    final trimmedCond = weatherCondition?.trim();
    if (trimmedCond != null &&
        trimmedCond.isNotEmpty &&
        trimmedCond != '전체') {
      conditionClause.write(' AND LOWER(w.weather_condition) = LOWER(?)');
      args.add(trimmedCond);
    }

    final outfitRows = await db.rawQuery('''
      SELECT o.outfit_id, o.name, o.description, o.rating, o.created_at
      FROM $outfitsTable o
      INNER JOIN $outfitWeatherTable w ON o.outfit_id = w.outfit_id
      WHERE w.temperature >= ? AND w.temperature <= ?$conditionClause
      ORDER BY o.rating DESC, o.created_at DESC, o.outfit_id DESC
    ''', args);

    return _hydrateOutfits(db, outfitRows);
  }

  Future<List<Outfit>> _hydrateOutfits(
    DatabaseExecutor db,
    List<Map<String, dynamic>> outfitRows,
  ) async {
    if (outfitRows.isEmpty) return [];

    final outfitIds =
        outfitRows.map((r) => (r['outfit_id'] as num).toInt()).toList();
    final placeholders = List.filled(outfitIds.length, '?').join(', ');

    final weatherRows = await db.query(
      outfitWeatherTable,
      where: 'outfit_id IN ($placeholders)',
      whereArgs: outfitIds,
    );
    final weatherByOutfitId = <int, OutfitWeatherInfo>{};
    for (final row in weatherRows) {
      final info = OutfitWeatherInfo.fromMap(row);
      if (info.outfitId != null) {
        weatherByOutfitId[info.outfitId!] = info;
      }
    }

    final itemRows = await db.rawQuery('''
      SELECT
        oc.outfit_id AS oc_outfit_id,
        oc.layer_role AS oc_layer_role,
        oc.z_index AS oc_z_index,
        c.clothes_id,
        c.image_path,
        c.clean_image_path,
        c.category,
        c.sub_category,
        c.color,
        c.color_hex,
        c.season,
        c.material,
        c.pattern,
        c.style_tags,
        c.created_at
      FROM $outfitClothesTable oc
      INNER JOIN $clothesTable c ON oc.clothes_id = c.clothes_id
      WHERE oc.outfit_id IN ($placeholders)
      ORDER BY oc.z_index DESC, oc.clothes_id ASC
    ''', outfitIds);

    final itemsByOutfitId = <int, List<OutfitItem>>{};
    for (final row in itemRows) {
      final oId = (row['oc_outfit_id'] as num).toInt();
      final clothes = ClothesItem.fromMap(row);
      final outfitItem = OutfitItem(
        clothes: clothes,
        layerRole: row['oc_layer_role'] as String?,
        zIndex: (row['oc_z_index'] as num?)?.toInt() ?? 0,
      );
      itemsByOutfitId.putIfAbsent(oId, () => []).add(outfitItem);
    }

    return outfitRows.map((row) {
      final oId = (row['outfit_id'] as num).toInt();
      return Outfit.fromMap(
        row,
        items: itemsByOutfitId[oId] ?? const [],
        weather: weatherByOutfitId[oId],
      );
    }).toList();
  }
}

final outfitDao = OutfitDao();
