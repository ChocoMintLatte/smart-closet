import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// SQLite Database Helper for Smart Closet (Hybrid Local-First)
/// Manages connection, schema creation, migrations, and foreign key enforcement.
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  static const String dbName = 'smart_closet.db';
  static const int dbVersion = 1;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(dbName);
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, fileName);

    return await openDatabase(
      path,
      version: dbVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
    );
  }

  /// Ensure foreign key constraints are enforced in SQLite
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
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

    await db.execute('CREATE INDEX idx_outfits_created ON outfits(created_at);');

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

    await db.execute('CREATE INDEX idx_weather_temp ON outfit_weather(temperature);');
  }

  /// Close the database instance
  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }

  /// Delete database file (used for testing or resetting data)
  Future<void> deleteDatabaseFile() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, dbName);
    await close();
    await deleteDatabase(path);
  }
}
