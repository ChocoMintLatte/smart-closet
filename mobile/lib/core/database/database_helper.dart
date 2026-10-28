import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// SQLite Database Helper for Smart Closet (Hybrid Local-First)
/// Manages connection, schema creation, migrations, and foreign key enforcement.
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  Database? _database;
  Future<Database>? _opening;
  final DatabaseFactory? _factory;
  final String? _path;

  static const String dbName = 'smart_closet.db';
  static const int dbVersion = 2;

  DatabaseHelper._init()
      : _factory = null,
        _path = null;

  /// Allows the same production schema to run against an isolated SQLite file.
  DatabaseHelper.forDatabase(
      {required DatabaseFactory factory, required String path})
      : _factory = factory,
        _path = path;

  Future<Database> get database async {
    if (_database != null) return _database!;
    return _opening ??= _open();
  }

  Future<Database> _open() async {
    try {
      return _database = await _initDB(dbName);
    } finally {
      _opening = null;
    }
  }

  Future<Database> _initDB(String fileName) async {
    final factory = _factory ?? databaseFactory;
    final path = _path ?? join(await factory.getDatabasesPath(), fileName);
    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: dbVersion,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  /// Ensure foreign key constraints are enforced in SQLite
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
  }

  /// Upgrade database schema across versions
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE clothes ADD COLUMN color_hex TEXT;');
    }
  }

  /// Create local SQLite tables and indexes conforming to ERD.md v2.0
  Future<void> _onCreate(Database db, int version) async {
    // 1. clothes (로컬 의류 카탈로그)
    await db.execute('''
      CREATE TABLE clothes (
        clothes_id INTEGER PRIMARY KEY AUTOINCREMENT,
        image_path TEXT NOT NULL,
        clean_image_path TEXT,
        category TEXT NOT NULL,
        sub_category TEXT,
        color TEXT,
        color_hex TEXT,
        season TEXT,
        material TEXT,
        pattern TEXT,
        style_tags TEXT,
        created_at TEXT NOT NULL
      );
    ''');

    await db.execute('CREATE INDEX idx_clothes_category ON clothes(category);');
    await db.execute('CREATE INDEX idx_clothes_color ON clothes(color);');
    await db.execute('CREATE INDEX idx_clothes_season ON clothes(season);');

    // 2. outfits (코디 마스터)
    await db.execute('''
      CREATE TABLE outfits (
        outfit_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT,
        rating INTEGER DEFAULT 5,
        created_at TEXT NOT NULL
      );
    ''');

    await db
        .execute('CREATE INDEX idx_outfits_created ON outfits(created_at);');

    // 3. outfit_clothes (코디-의류 N:M 관계 및 레이어)
    await db.execute('''
      CREATE TABLE outfit_clothes (
        outfit_id INTEGER NOT NULL,
        clothes_id INTEGER NOT NULL,
        layer_role TEXT DEFAULT 'top',
        z_index INTEGER DEFAULT 0,
        PRIMARY KEY (outfit_id, clothes_id),
        FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE,
        FOREIGN KEY (clothes_id) REFERENCES clothes(clothes_id) ON DELETE CASCADE
      );
    ''');

    // 4. outfit_weather (코디 착용 당시 날씨 스냅샷 1:1)
    await db.execute('''
      CREATE TABLE outfit_weather (
        weather_id INTEGER PRIMARY KEY AUTOINCREMENT,
        outfit_id INTEGER NOT NULL UNIQUE,
        temperature REAL NOT NULL,
        feels_like REAL NOT NULL,
        weather_condition TEXT NOT NULL,
        humidity INTEGER,
        wind_speed REAL,
        recorded_date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE
      );
    ''');

    await db.execute(
        'CREATE INDEX idx_weather_temp ON outfit_weather(temperature);');
  }

  /// Close the database instance
  Future<void> close() async {
    if (_opening != null) await _opening;
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }

  /// Delete database file (used for testing or resetting data)
  Future<void> deleteDatabaseFile() async {
    final factory = _factory ?? databaseFactory;
    final path = _path ?? join(await factory.getDatabasesPath(), dbName);
    await close();
    await factory.deleteDatabase(path);
  }
}
