import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/server/server_origin.dart';
import '../../core/session/session.dart';

part 'typed_email.g.dart';

/// The email typed at sign-in, which `/forgot-password` starts with. In memory only, never in the address. It goes when
/// a session starts, and it is never offered to another server.
@Riverpod(keepAlive: true)
class TypedEmail extends _$TypedEmail {
  @override
  String build() {
    ref.watch(serverOriginProvider);
    ref.watch(sessionProvider.select((session) => session is SignedIn));
    return '';
  }

  // ignore: use_setters_to_change_properties
  void keep(String email) => state = email.trim();
}
