import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/l10n.dart';
import '../session/session.dart';
import 'placeholder.dart';
import 'return_path.dart';

SessionState _session(BuildContext context) => ProviderScope.containerOf(context, listen: false).read(sessionProvider);

/// For the routes that only a member may see. Nobody is signed in: the sign-in screen, which keeps the address that the
/// person asked for in `from`. After "Sign out" it keeps nothing, so the next sign-in opens Now.
String? requireMember(BuildContext context, GoRouterState state) => switch (_session(context)) {
  SignedOut(:final onPurpose) => Uri(
    path: '/signin',
    queryParameters: onPurpose || '${state.uri}' == '/now' ? null : {'from': '${state.uri}'},
  ).toString(),
  _ => null,
};

/// For sign-in and "create a household". A member who is signed in goes to the address in `from`, or to Now. A sign-in
/// ends here too: the session changes, and the router asks again.
String? redirectIfMember(BuildContext context, GoRouterState state) => switch (_session(context)) {
  SignedIn() => returnPath(state.uri.queryParameters['from']),
  _ => null,
};

/// Shows [child] once the app knows who is signed in, or that nobody is. Nothing of a screen is built before, so no
/// screen reads anything too early.
class SessionGate extends ConsumerWidget {
  const SessionGate({super.key, this.member = true, required this.child});

  /// Whether the child needs a member.
  final bool member;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The parts that this shows. A new copy of the member draws nothing again here.
    final (known, signedIn, failed) = ref.watch(
      sessionProvider.select((s) => (s is! SessionUnknown, s is SignedIn, s is SessionUnknown && s.failed)),
    );
    if (known && signedIn == member) return child;
    // The redirect to the other side of the gate comes in the same moment.
    if (known) return const SizedBox.shrink();
    if (!failed) return PlaceholderPage(context.l10n.sessionChecking);
    return PlaceholderPage(
      context.l10n.sessionUnavailable,
      action: context.l10n.sessionRetry,
      onAction: () => ref.read(sessionProvider.notifier).refresh(),
    );
  }
}
