import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/api.dart';
import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/query/query.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/session/session_epoch.dart';

part 'items_queries.g.dart';

/// What makes the items read again. A deleted place gives its items to the place above it, a renamed one shows on their
/// path, and the household's time zone decides which day is today.
const itemEvents = {LiveEvent.items, LiveEvent.places, LiveEvent.household};

const _stale = Duration(minutes: 1);

/// The items of a place as far as they were read: the server gives them a page at a time, in the order of their names.
@immutable
class ItemsOfPlace {
  const ItemsOfPlace({required this.items, required this.pages, required this.more, this.sought});

  final List<ItemRow> items;
  final int pages;

  /// The place holds more than this.
  final bool more;

  /// The marked item that this read went looking for.
  final String? sought;
}

/// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
/// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.
@Riverpod(keepAlive: true)
class PlaceItems extends _$PlaceItems with Query<ItemsOfPlace> {
  int _pages = 1;
  String? _mark;
  String? _reachedFor;

  @override
  Answer<ItemsOfPlace> build(String placeId) => query(rereadOn: itemEvents, staleAfter: _stale);

  @override
  Future<ItemsOfPlace> read(HomeganizrApi api, CancelToken cancel) async {
    final pages = _pages;
    final mark = _mark;
    final found = <String, ItemRow>{};
    String? cursor;
    var read = 0;
    bool? isHere;
    while (true) {
      final page = await api.items.listItems(placeId: placeId, cursor: cursor, cancelToken: cancel);
      for (final item in page.items) {
        found[item.id] = item;
      }
      cursor = page.nextCursor;
      read += 1;
      if (cursor == null) break;
      if (read < pages) continue;
      if (mark == null || found.containsKey(mark)) break;
      isHere ??= await _isHere(api, mark, cancel);
      if (!isHere) break;
    }
    return ItemsOfPlace(items: [...found.values], pages: read, more: cursor != null, sought: mark);
  }

  /// Whether the marked item is in this place, further down than what was read.
  Future<bool> _isHere(HomeganizrApi api, String itemId, CancelToken cancel) async {
    try {
      return (await api.items.getItem(itemId: itemId, cancelToken: cancel)).placeId == placeId;
    } on NoAnswer {
      rethrow;
    } on RequestFailure {
      return false;
    }
  }

  /// "Show more" was pressed, and what it asked for is not on screen yet.
  bool get wantsMore => switch (state.data) {
    final list? => _pages > list.pages,
    null => false,
  };

  /// Reads one page further. It does nothing while that read is on its way.
  void showMore() {
    final list = state.data;
    if (list == null || !list.more || (wantsMore && state.reading)) return;
    _pages = list.pages + 1;
    outdated();
  }

  /// Names the item to mark, before the read or after it: a list that stops short of it is read again, further.
  void lookFor(String? itemId) {
    _mark = itemId;
    final list = state.data;
    if (itemId == null) _reachedFor = null;
    if (itemId == null || itemId == _reachedFor || list == null) return;
    if (!list.more || list.sought == itemId || list.items.any((item) => item.id == itemId)) return;
    _reachedFor = itemId;
    // Widgets call this while they are being built.
    scheduleMicrotask(outdated);
  }

  @override
  void drop() {
    _pages = 1;
    _mark = null;
    _reachedFor = null;
    super.drop();
  }
}

/// One item with its notes: what the item form shows.
@riverpod
class OneItem extends _$OneItem with Query<Item> {
  @override
  Answer<Item> build(String itemId) => query(rereadOn: itemEvents, staleAfter: _stale);

  @override
  Future<Item> read(HomeganizrApi api, CancelToken cancel) => api.items.getItem(itemId: itemId, cancelToken: cancel);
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

/// The writes about items. Each throws a [RequestFailure] when the server refuses it or does not answer. After each,
/// whatever its outcome, everything that shows items is read again.
///
/// ```dart
/// final sameSession = ref.read(sessionEpochProvider).mark();
/// final saved = await ref.read(itemWritesProvider).createItem(request);
/// if (!sameSession()) return;
/// ```
class ItemWrites {
  const ItemWrites(this._ref);

  final Ref _ref;

  Future<Item> createItem(CreateItemRequest item) => _write((items) => items.createItem(body: item));

  /// Sends only what [changes] holds: a field that is null there stays as it is. `noQuantity`, `noMinimum` and
  /// `noExpiry` clear one.
  Future<Item> updateItem(String itemId, UpdateItemRequest changes) =>
      _write((items) => items.updateItem(itemId: itemId, body: changes));

  Future<Item> moveItem(String itemId, {required String placeId}) => _write(
    (items) => items.moveItem(
      itemId: itemId,
      body: MoveItemRequest(placeId: placeId),
    ),
  );

  Future<void> deleteItem(String itemId) => _write((items) => items.deleteItem(itemId: itemId));

  Future<T> _write<T>(Future<T> Function(ItemsClient items) send) async {
    final sameSession = _ref.read(sessionEpochProvider).mark();
    try {
      return await send(_ref.read(apiProvider).items);
    } finally {
      if (sameSession()) _ref.read(queryHubProvider).event(LiveEvent.items);
    }
  }
}

@Riverpod(keepAlive: true)
ItemWrites itemWrites(Ref ref) => ItemWrites(ref);
