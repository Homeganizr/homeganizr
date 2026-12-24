import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/l10n.dart';
import '../server/server_origin.dart';
import '../session/session.dart';
import 'placeholder.dart';
import 'return_path.dart';

SessionState _session(BuildContext context) => ProviderScope.containerOf(context, listen: false).read(sessionProvider);

/// The screen that asks a phone for the address of its server.
const serverPath = '/server';

/// Before every route. Without a server there is nothing to show but the question for its address.
String? requireServer(BuildContext context, GoRouterState state) =>
    ProviderScope.containerOf(context, listen: false).read(serverOriginProvider) == null && state.uri.path != serverPath
    ? serverPath
    : null;

/// For the routes that only a member may see. Nobody is signed in: the sign-in screen, which keeps the address that the
/// person asked for in `from`. After "Sign out" it keeps nothing, so the next sign-in opens Now.
String? requireMember(BuildContext context, GoRouterState state) {
  final session = _session(context);
  if (session is! SignedOut) return null;
  final from = _withWayBack(withoutToken(state.uri), state.extra);
  return Uri(path: '/signin', queryParameters: session.onPurpose || from == '/now' ? null : {'from': from}).toString();
}

/// A redirect drops the `extra` of a route. So the address that the editor returns to (`EditorOrigin`) goes into the
/// editor's own address, as [wayBackParameter].
String _withWayBack(Uri address, Object? extra) {
  if (extra case {'from': final String back} when returnPath(back) != '/now') {
    return '${address.replace(queryParameters: {...address.queryParametersAll, wayBackParameter: returnPath(back)})}';
  }
  return '$address';
}

/// For sign-in and "create a household". A member who is signed in goes to the address in `from`, or to Now. A sign-in
/// ends here too: the session changes, and the router asks again.
String? redirectIfMember(BuildContext context, GoRouterState state) => switch (_session(context)) {
  SignedIn() => returnPath(state.uri.queryParameters['from']),
  _ => null,
};

/// Shows [child] once the app knows who is signed in, or that nobody is. Nothing of a screen is built before, so no
/// screen reads anything too early.
///
/// When another member takes over, everything below goes for one frame: a new key alone would not do, because the
/// navigator of the member's screens has a global key and would keep its state, with the open forms in it.
class SessionGate extends ConsumerStatefulWidget {
  const SessionGate({super.key, this.member = true, required this.child});

  /// Whether the child needs a member.
  final bool member;
  final Widget child;

  @override
  ConsumerState<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends ConsumerState<SessionGate> {
  int? _shown;

  @override
  Widget build(BuildContext context) {
    // The parts that this shows. A new copy of the member draws nothing again here.
    final (known, failed) = ref.watch(
      sessionProvider.select((s) => (s is! SessionUnknown, s is SessionUnknown && s.failed)),
    );
    final session = ref.watch(sessionNumberProvider);
    if (known && (session != null) == widget.member) {
      final before = _shown;
      _shown = session;
      if (before == null || before == session) return widget.child;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return const SizedBox.shrink();
    }
    // The redirect to the other side of the gate comes in the same moment.
    if (known) return const SizedBox.shrink();
    if (!failed) return PlaceholderPage(context.l10n.sessionChecking);
    return PlaceholderPage(
      context.l10n.sessionUnavailable,
      action: context.l10n.sessionRetry,
      onAction: () => ref.read(sessionProvider.notifier).refresh(),
      // The server may have moved. In a browser the member opens the new address.
      other: kIsWeb ? null : context.l10n.serverChange,
      onOther: () => context.go(serverPath),
    );
  }
}
