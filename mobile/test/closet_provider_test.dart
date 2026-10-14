import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/providers/closet_provider.dart';

class PendingDao extends ClothesDao {
  final pending = <Completer<List<ClothesItem>>>[];
  @override
  Future<List<ClothesItem>> getAll(
      {String? category, String? season, String? color}) {
    final result = Completer<List<ClothesItem>>();
    pending.add(result);
    return result.future;
  }
}

void main() {
  test('late query results cannot overwrite the latest filter selection',
      () async {
    final dao = PendingDao();
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    final first = notifier.fetchClothes(category: '상의');
    final second = notifier.fetchClothes(category: '하의');
    dao.pending[1].complete([]);
    await second;
    dao.pending[0].completeError(StateError('old request failed'));
    await first;
    expect(notifier.state.selectedCategory, '하의');
    expect(notifier.state.errorMessage, isNull);
    expect(notifier.state.isLoading, isFalse);
    notifier.dispose();
  });

  test('completion after disposal does not update state', () async {
    final dao = PendingDao();
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    final request = notifier.fetchClothes();
    notifier.dispose();
    dao.pending.single.complete([]);
    await request;
  });
}
