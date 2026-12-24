import 'package:dio/dio.dart';

import 'keepalive_other.dart' if (dart.library.js_interop) 'keepalive_web.dart' as platform;

/// The mark of a request that the browser still delivers when its page closes. Only for a small one that must not be
/// lost:
///
/// ```dart
/// api.items.changeItemQuantity(itemId: id, body: change, extras: outlivesPage);
/// ```
const outlivesPage = <String, Object>{'homeganizr.outlives-page': true};

bool isToOutlivePage(RequestOptions request) => request.extra.containsKey(outlivesPage.keys.single);

/// Sends the marked requests in the way that survives the page, and all others through [usual].
HttpClientAdapter withKeepalive(HttpClientAdapter usual) => platform.withKeepalive(usual);
