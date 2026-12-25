import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/household/today.dart';
import '../../../core/query/paged_query.dart';

part 'items_queries.g.dart';

/// What makes the items read again. A deleted place gives its items to the place above it, a renamed one shows on their
/// path, and the household's time zone decides which day is today.
const itemEvents = {LiveEvent.items, LiveEvent.places, LiveEvent.household};

const _stale = Duration(minutes: 1);

/// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.
@Riverpod(keepAlive: true)
class PlaceItems extends _$PlaceItems with Query<Pages<ItemRow>>, PagedQuery<ItemRow> {
  String? _mark;

  /// The mark that the last read went looking for.
  String? _sought;

  @override
  Answer<Pages<ItemRow>> build(String placeId) => query(rereadOn: itemEvents, staleAfter: _stale);

  @override
  Future<OnePage<ItemRow>> readPage(HomeganizrApi api, String? cursor, CancelToken cancel) async {
    final page = await api.items.listItems(placeId: placeId, cursor: cursor, cancelToken: cancel);
    return (rows: page.items, next: page.nextCursor);
  }

  @override
  Object idOf(ItemRow row) => row.id;

  @override
  Future<Pages<ItemRow>> read(HomeganizrApi api, CancelToken cancel) async {
    final mark = _sought = _mark;
    var pages = await super.read(api, cancel);
    if (mark == null || _shows(pages, mark) || !pages.hasMore || !await _isHere(api, mark, cancel)) return pages;
    while (pages.hasMore && !_shows(pages, mark)) {
      final page = await readPage(api, pages.nextCursor, cancel);
      final rows = {for (final row in pages.rows) row.id: row, for (final row in page.rows) row.id: row};
      pages = Pages(rows: [...rows.values], count: pages.count + 1, nextCursor: page.next);
    }
    return pages;
  }

  static bool _shows(Pages<ItemRow> pages, String itemId) => pages.rows.any((row) => row.id == itemId);

  /// Whether the marked item is in this place at all: without this, a wrong mark would read the whole list.
  Future<bool> _isHere(HomeganizrApi api, String itemId, CancelToken cancel) async {
    try {
      return (await api.items.getItem(itemId: itemId, cancelToken: cancel)).placeId == placeId;
    } on NoAnswer {
      rethrow;
    } on RequestFailure {
      return false;
    }
  }

  /// Names the item to mark, before the read or after it: a list that stops short of it is read again, further.
  void lookFor(String? itemId) {
    _mark = itemId;
    final pages = state.data;
    if (itemId == null || itemId == _sought || pages == null || !pages.hasMore || _shows(pages, itemId)) return;
    _sought = itemId;
    // Widgets call this while they are being built.
    scheduleMicrotask(reread);
  }

  @override
  void drop() {
    _mark = _sought = null;
    super.drop();
  }
}

/// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
/// that are chosen there and not saved yet.
@riverpod
class OneItem extends _$OneItem with Query<ItemDetail> {
  bool _isDeleted = false;

  @override
  Answer<ItemDetail> build(String itemId) {
    // When a task is next depends on the day, and the answer does not name its day. The server may need a moment after
    // midnight, so it is asked twice.
    Timer? again;
    ref
      ..onDispose(() => again?.cancel())
      ..listen(householdDayProvider, (before, day) {
        if (before == null || day == null) return;
        outdated();
        again?.cancel();
        again = Timer(Query.dayPauses.first, outdated);
      });
    return query(rereadOn: {...itemEvents, LiveEvent.tasks}, staleAfter: _stale);
  }

  @override
  Future<ItemDetail> read(HomeganizrApi api, CancelToken cancel) =>
      api.items.getItem(itemId: itemId, cancelToken: cancel);

  /// Puts in the item that a write brought back. That answer says nothing of the tasks, so they stay as they were read.
  void putItem(Item item, {bool then = true}) {
    if (state.data case final before?) return put(before.withItem(item), then: then);
    if (then) reread();
  }

  /// This window deleted it. It is not read again while its screen closes: the answer would be a 404.
  void deleted() => _isDeleted = true;

  @override
  void outdated() {
    if (!_isDeleted) super.outdated();
  }
}

extension ItemOfDetail on ItemDetail {
  /// The item alone, as a write takes it and brings it back.
  Item get item => Item(
    id: id,
    placeId: placeId,
    name: name,
    notes: notes,
    quantity: quantity,
    minimum: minimum,
    expiresOn: expiresOn,
    picture: picture,
  );

  ItemDetail withItem(Item item) => ItemDetail(
    id: item.id,
    placeId: item.placeId,
    name: item.name,
    notes: item.notes,
    quantity: item.quantity,
    minimum: item.minimum,
    expiresOn: item.expiresOn,
    picture: item.picture,
    tasks: tasks,
    moreTasks: moreTasks,
  );
}

/// What expires in the next 7 days and what has expired, anywhere in the home. It depends on the household's day.
@Riverpod(keepAlive: true)
class ItemsExpiring extends _$ItemsExpiring with Query<ExpiringItems> {
  @override
  Answer<ExpiringItems> build() => query(rereadOn: itemEvents, staleAfter: _stale, dayOf: (list) => list.today);

  @override
  Future<ExpiringItems> read(HomeganizrApi api, CancelToken cancel) => api.items.listExpiringItems(cancelToken: cancel);
}

/// What there is less of than the household likes to keep.
@Riverpod(keepAlive: true)
class ItemsLow extends _$ItemsLow with Query<LowItems> {
  @override
  Answer<LowItems> build() => query(rereadOn: itemEvents, staleAfter: _stale);

  @override
  Future<LowItems> read(HomeganizrApi api, CancelToken cancel) => api.items.listLowItems(cancelToken: cancel);
}
