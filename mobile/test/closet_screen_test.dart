import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/screens/closet_screen.dart';

class ScreenDao extends ClothesDao {
  ClothesItem? item = ClothesItem(
      clothesId: 1,
      imagePath: '',
      category: '상의',
      subCategory: '셔츠',
      color: 'Navy',
      season: '봄, 가을',
      material: '면',
      pattern: '단색',
      styleTags: '미니멀',
      createdAt: DateTime.utc(2026));
  int updates = 0;
  int deletes = 0;
  @override
  Future<List<ClothesItem>> getAll(
          {String? category, String? season, String? color}) async =>
      item == null ? [] : [item!];
  @override
  Future<int> update(ClothesItem value) async {
    item = value;
    updates++;
    return 1;
  }

  @override
  Future<int> delete(int id) async {
    item = null;
    deletes++;
    return 1;
  }
}

void main() {
  testWidgets(
      'detail opens offline edit form and saves metadata without losing existing fields',
      (tester) async {
    final dao = ScreenDao();
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    await notifier.fetchClothes();
    await tester.pumpWidget(ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: ClosetScreen())));
    await tester.ensureVisible(find.text('셔츠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('셔츠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('의류 정보 수정'));
    await tester.pumpAndSettle();
    final color = find.widgetWithText(TextFormField, 'Navy');
    await tester.ensureVisible(color);
    await tester.pumpAndSettle();
    await tester.enterText(color, 'Beige');
    final save = find.text('수정 내용 저장');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(dao.updates, 1);
    expect(dao.item!.color, 'Beige');
    expect(dao.item!.season, '봄, 가을');
    expect(dao.item!.material, '면');
    expect(dao.item!.styleTags, '미니멀');
    expect(find.text('내 디지털 옷장'), findsOneWidget);
  });

  testWidgets('delete requires confirmation and updates the closet',
      (tester) async {
    final dao = ScreenDao();
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    await notifier.fetchClothes();
    await tester.pumpWidget(ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: ClosetScreen())));
    await tester.ensureVisible(find.text('셔츠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('셔츠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('의류 삭제'));
    await tester.pumpAndSettle();
    expect(dao.deletes, 0);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(dao.deletes, 1);
    expect(find.textContaining('등록된 의류가 없습니다'), findsOneWidget);
  });
}
