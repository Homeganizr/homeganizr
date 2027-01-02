import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/l10n.dart';
import '../server/app_version.dart';
import '../server/server_feature.dart';
import '../server/server_origin.dart';
import '../session/session.dart';
import 'placeholder.dart';
import 'return_path.dart';

SessionState _session(BuildContext context) => ProviderScope.containerOf(context, listen: false).read(sessionProvider);

/// The screen that asks a phone for the address of its server.
const serverPath = '/server';

/// The first run of a server that has no household yet.
const setupPath = '/setup';

/// Before every route. Without a server there is nothing to show but the question for its address, and while the server
/// has no household, nothing but its first run. After that, the address of the first run leads to Now.
String? requireHousehold(BuildContext context, GoRouterState state) {
  final path = state.uri.path;
  final origin = ProviderScope.containerOf(context, listen: false).read(serverOriginProvider);
  if (origin == null) return path == serverPath ? null : serverPath;
  return switch (_session(context)) {
    SessionUnknown() => null,
    // A phone can go to another server.
    NotSetUp() => path == setupPath || (!kIsWeb && path == serverPath) ? null : setupPath,
    SignedOut() || SignedIn() => path == setupPath ? '/now' : null,
  };
}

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

/// For the screens of a person who is not signed in. A member who is signed in goes to the address in `from`, or to Now.
/// A sign-in ends here too: the session changes, and the router asks again.
String? redirectIfMember(BuildContext context, GoRouterState state) => switch (_session(context)) {
  SignedIn() => returnPath(state.uri.queryParameters['from']),
  _ => null,
};

/// For the screen that asks for the address of the server. A member who is signed in has no business there, unless the
/// app is too old for the server, or the server for the app: then it is the one way out.
String? redirectIfSettled(BuildContext context, GoRouterState state) {
  final providers = ProviderScope.containerOf(context, listen: false);
  final stopped = providers.read(tooOldProvider) != null || providers.read(serverTooOldProvider) != null;
  return stopped ? null : redirectIfMember(context, state);
}

/// Shows [child] once the app knows who is signed in, or that nobody is. Nothing of a screen is built before, so no
/// screen reads anything too early.
///
/// When another member takes over, everything below goes for one frame: a new key alone would not do, because the
/// navigator of the member's screens has a global key and would keep its state, with the open forms in it.
///
/// A screen for nobody is bound to its server. On a phone that goes to another one, it starts empty, also when the new
/// server answers before a frame was drawn.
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
    final child = widget.member
        ? widget.child
        : KeyedSubtree(key: ValueKey(ref.watch(serverOriginProvider)), child: widget.child);
    if (known && (session != null) == widget.member) {
      final before = _shown;
      _shown = session;
      if (before == null || before == session) return child;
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
