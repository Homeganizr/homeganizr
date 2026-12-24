import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server/server_origin.dart';

/// The browser sends the session cookie with the request, and asks the server each time whether its own copy may still
/// be shown.
ImageProvider storedImage(WidgetRef ref, String path, {required String size}) =>
    NetworkImage('${ref.read(serverOriginProvider)}$path?size=$size');
