import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../api/gen/homeganizr_api.dart';
import 'query.dart';

export 'query.dart';

/// One page as the server gives it. [next] is its `next_cursor`.
typedef OnePage<R> = ({List<R> rows, String? next});

/// The pages of a list that were read, joined.
@immutable
final class Pages<R extends Object> {
  const Pages({required this.rows, required this.count, this.nextCursor}) : _wanted = count;
  const Pages._(this.rows, this.count, this.nextCursor, this._wanted);

  final List<R> rows;

  /// How many pages [rows] holds.
  final int count;
  final String? nextCursor;

  /// How many pages the next read brings.
  final int _wanted;

  bool get hasMore => nextCursor != null;

  /// The same pages with other rows, for a change laid over them.
  Pages<R> withRows(List<R> rows) => Pages._(rows, count, nextCursor, _wanted);
}

/// A [Query] of a list that the server gives a page at a time.
///
/// ```dart
/// @riverpod
/// class PlaceItems extends _$PlaceItems with Query<Pages<ItemRow>>, PagedQuery<ItemRow> {
///   @override
///   Answer<Pages<ItemRow>> build(String placeId) => query(rereadOn: {LiveEvent.items});
///   …
/// }
/// ```
///
/// Every read starts from the first page and brings as many pages as are shown, so a live change is taken in wherever
/// it is and never shortens the list. "More" is the same read with one page more.
mixin PagedQuery<R extends Object> on Query<Pages<R>> {
  /// Reads the page that starts at [cursor], or the first one.
  @visibleForOverriding
  Future<OnePage<R>> readPage(HomeganizrApi api, String? cursor, CancelToken cancel);

  /// A row can come twice when the list changes between two pages.
  @visibleForOverriding
  Object idOf(R row);

  @override
  Future<Pages<R>> read(HomeganizrApi api, CancelToken cancel) async {
    final wanted = state.data?._wanted ?? 1;
    final rows = <Object, R>{};
    var count = 0;
    String? cursor;
    do {
      final page = await readPage(api, cursor, cancel);
      for (final row in page.rows) {
        rows[idOf(row)] = row;
      }
      cursor = page.next;
      count += 1;
    } while (cursor != null && count < wanted);
    return Pages(rows: [...rows.values], count: count, nextCursor: cursor);
  }

  /// For the "Show more" key, also after it failed. It does nothing while the next page is on its way.
  void more() {
    final pages = state.data;
    if (pages == null || !pages.hasMore || state.moreBusy) return;
    // A failure of an earlier read is not a failure of this one.
    final again = state.moreFailed;
    state = Answer(
      data: Pages._(pages.rows, pages.count, pages.nextCursor, pages.count + 1),
      readNumber: state.readNumber,
      failure: again ? state.failure : null,
      failedIn: again ? state.failedIn : null,
      reading: state.reading,
    );
    reread();
  }
}

extension MoreOfPages<R extends Object> on Answer<Pages<R>> {
  bool get _asksMore => switch (data) {
    final pages? => pages._wanted > pages.count,
    null => false,
  };

  /// Whether the next page is on its way.
  bool get moreBusy => _asksMore && reading;

  /// Whether the next page could not be read: say it beside the "Show more" key, not above the list. `errorView` has the
  /// words. It stays while the next try is on its way.
  bool get moreFailed => _asksMore && failure != null;
}
