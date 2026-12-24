import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

export 'lasting_adapter_other.dart' if (dart.library.js_interop) 'lasting_adapter_web.dart';

/// The mark, in the `extra` of a request, that it must reach the server also when the page closes.
const lastsBeyondPage = 'homeganizr.lasting';

/// Sends an ordinary request through [adapter]. When the app gives it up, the request fails, and nothing else does.
///
/// dio's adapter for the browser reads the body before it listens to its own answer. A request with a body that is given
/// up in that moment throws an error that nobody can catch. So a request that is given up already is not sent, and the
/// adapter hears of a later one after it has read the body, which takes no more than one turn.
Future<ResponseBody> fetchWithBody(
  HttpClientAdapter adapter,
  RequestOptions options,
  Stream<Uint8List> body,
  Future<void>? cancelled,
) async {
  if (options.cancelToken?.cancelError case final error?) throw error;
  return adapter.fetch(options, body, cancelled?.then((_) => Future<void>(() {})));
}
