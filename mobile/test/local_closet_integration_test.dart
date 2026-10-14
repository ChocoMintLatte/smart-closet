import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/storage/clothes_image_draft.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/providers/closet_provider.dart';

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late DatabaseHelper helper;
  late LocalFileManager files;
  late ClothesDao dao;

  ClothesItem item(
          {int id = 0,
          String category = '상의',
          String season = '봄, 가을',
          String color = 'Navy',
          String image = '',
          String? clean}) =>
      ClothesItem(
          clothesId: id,
          category: category,
          season: season,
          color: color,
          imagePath: image,
          cleanImagePath: clean,
          createdAt: DateTime.utc(2026, 10, 7));

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('smart_closet_test_');
    helper = DatabaseHelper.forDatabase(
        factory: databaseFactoryFfi, path: p.join(temp.path, 'closet.db'));
    files =
        LocalFileManager.inDirectory(Directory(p.join(temp.path, 'documents')));
    dao = ClothesDao(dbHelper: helper, fileManager: files);
  });
  tearDown(() async {
    await helper.close();
    if (!p.isWithin(Directory.systemTemp.path, temp.path)) {
      throw StateError('Unexpected test directory');
    }
    await temp.delete(recursive: true);
  });

  test('production SQLite schema persists inserts and updates after reopening',
      () async {
    final id = await dao.insert(item());
    await helper.close();
    final restored = (await dao.getById(id))!;
    expect(restored.color, 'Navy');
    await dao.update(ClothesItem.fromMap(
        {...restored.toMap(), 'color': 'Beige', 'material': '면'}));
    await helper.close();
    expect((await dao.getById(id))!.material, '면');
    expect((await dao.getById(id))!.color, 'Beige');
  });

  test('category, compound season and literal color filters combine', () async {
    await dao.insert(item());
    await dao.insert(item(season: '봄/여름', color: 'White'));
    await dao.insert(item(category: '하의', season: '사계절'));
    await dao.insert(item(season: '겨울', color: '100% Navy'));
    expect(await dao.getAll(category: '상의', season: '봄', color: 'nav'),
        hasLength(1));
    expect(await dao.getAll(season: '여름'), hasLength(2));
    expect(await dao.getAll(season: '사계절'), hasLength(1));
    expect(await dao.getAll(color: '%'), hasLength(1));
    expect(await dao.getAll(color: '_'), isEmpty);
  });

  test(
      'delete cleans photos and CASCADE mappings while preserving outfit and other clothes',
      () async {
    final source =
        await File(p.join(temp.path, 'camera.jpg')).writeAsBytes([1, 2, 3]);
    final original = await files.saveOriginalImage(source);
    final clean = await files.saveCleanImageFromBase64(base64Encode([4, 5, 6]));
    final id = await dao.insert(item(image: original, clean: clean));
    final otherId = await dao.insert(item(category: '하의'));
    final db = await helper.database;
    final outfit = await db
        .insert('outfits', {'name': 'sample', 'created_at': '2026-10-07'});
    await db.insert('outfit_clothes', {'outfit_id': outfit, 'clothes_id': id});
    await db
        .insert('outfit_clothes', {'outfit_id': outfit, 'clothes_id': otherId});
    expect(await dao.delete(id), 1);
    expect(await files.resolveFile(original), isNull);
    expect(await files.resolveFile(clean), isNull);
    expect(await db.query('outfit_clothes'), hasLength(1));
    expect(await db.query('outfits'), hasLength(1));
    expect(await dao.getById(otherId), isNotNull);
    expect(await dao.delete(id), 0);
  });

  test('failed DB deletion preserves both the record and image', () async {
    final image = await files.saveCleanImageFromBase64(base64Encode([1]));
    final id = await dao.insert(item(image: image));
    final db = await helper.database;
    await db.execute(
        "CREATE TRIGGER block_delete BEFORE DELETE ON clothes BEGIN SELECT RAISE(ABORT, 'test failure'); END");
    await expectLater(dao.delete(id), throwsA(isA<DatabaseException>()));
    expect(await dao.getById(id), isNotNull);
    expect(await files.resolveFile(image), isNotNull);
  });

  test('duplicate IDs do not silently replace records or erase mappings',
      () async {
    final id = await dao.insert(item());
    final db = await helper.database;
    final outfit = await db
        .insert('outfits', {'name': 'sample', 'created_at': '2026-10-07'});
    await db.insert('outfit_clothes', {'outfit_id': outfit, 'clothes_id': id});
    await expectLater(dao.insert(item(id: id, color: 'Red')),
        throwsA(isA<DatabaseException>()));
    expect((await dao.getById(id))!.color, 'Navy');
    expect(await db.query('outfit_clothes'), hasLength(1));
  });

  test(
      'shared and missing image files are handled without deleting other items photos',
      () async {
    final image = await files.saveCleanImageFromBase64(base64Encode([1]));
    final first = await dao.insert(item(image: image));
    final second =
        await dao.insert(item(image: image, clean: 'clothes/missing.png'));
    await dao.delete(first);
    expect(await files.resolveFile(image), isNotNull);
    await dao.delete(second);
    expect(await files.resolveFile(image), isNull);
  });

  test('file operations cannot resolve or delete paths outside clothes sandbox',
      () async {
    final outside =
        await File(p.join(temp.path, 'outside.jpg')).writeAsBytes([1]);
    expect(await files.deleteImageFile(outside.path), isFalse);
    expect(await files.resolveFile(p.join('..', 'outside.jpg')), isNull);
    expect(await outside.exists(), isTrue);
  });

  test('draft replacement and cancellation delete only uncommitted photos',
      () async {
    final source =
        await File(p.join(temp.path, 'camera.jpg')).writeAsBytes([1]);
    final draft = ClothesImageDraft(files);
    final first = await draft.saveOriginal(source);
    await draft.clear();
    expect(await files.resolveFile(first), isNull);
    final second = await draft.saveOriginal(source);
    final clean = await draft.saveClean(base64Encode([1]));
    await draft.dispose();
    expect(await files.resolveFile(second), isNull);
    expect(await files.resolveFile(clean), isNull);
    expect(await source.exists(), isTrue);
    expect(await draft.saveOriginal(source), isNull);
    expect(await (await files.init()).list().toList(), isEmpty);
  });

  test('committed draft survives screen disposal', () async {
    final draft = ClothesImageDraft(files);
    final path = await draft.saveClean(base64Encode([1]));
    draft.commit();
    await draft.dispose();
    expect(await files.resolveFile(path), isNotNull);
  });

  test(
      'provider retains combined filters after mutations and clears them explicitly',
      () async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    addTearDown(notifier.dispose);
    await notifier.fetchClothes(category: '상의', season: '봄', color: 'Navy');
    expect(await notifier.addClothesItem(item()), isTrue);
    expect(notifier.state.items, hasLength(1));
    expect(await notifier.addClothesItem(item(color: 'Red')), isTrue);
    expect(notifier.state.items, hasLength(1));
    expect(notifier.state.selectedColor, 'Navy');
    await notifier.fetchClothes(category: null);
    expect(notifier.state.selectedCategory, isNull);
    expect(notifier.state.selectedSeason, '봄');
    await notifier.clearFilters();
    expect(notifier.state.selectedSeason, isNull);
    expect(notifier.state.selectedColor, isNull);
    expect(notifier.state.items, hasLength(2));
    await notifier.deleteClothes(notifier.state.items.first.clothesId);
    expect(notifier.state.items, hasLength(1));
  });
}
