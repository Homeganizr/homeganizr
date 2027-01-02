import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/device/window.dart';
import '../core/l10n/l10n.dart';
import '../core/routing/gates.dart';
import '../core/server/app_version.dart';
import '../core/server/server_feature.dart';
import '../core/server/server_health.dart';
import '../core/server/server_origin.dart';
import '../design/design.dart';
import 'stop_screen.dart';

/// Puts [TooOldScreen] in the place of [child], which is the whole app, while the app is too old for its server, and
/// [ServerTooOldScreen] while the server is too old for the app. When both are so, the first wins: the newer app may work
/// with this server. Nothing of the app stays below either: no screen, no dialog, and no way back to one. The address in
/// a browser stays as it is.
///
/// On a phone, "Change the server" opens the app again at the screen for the address, and at no other: as soon as the
/// address of the app is another one, this screen is back, or the new server has ended it.
class TooOldGate extends ConsumerStatefulWidget {
  const TooOldGate({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<TooOldGate> createState() => _TooOldGateState();
}

class _TooOldGateState extends ConsumerState<TooOldGate> {
  /// The member asked for another server.
  bool _changing = false;

  /// The screen for the address is open. The router needs a moment to get there.
  bool _arrived = false;

  bool get _isThere => widget.router.routerDelegate.currentConfiguration.uri.path == serverPath;

  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_onRoute);
  }

  @override
  void didUpdateWidget(TooOldGate old) {
    super.didUpdateWidget(old);
    if (old.router == widget.router) return;
    old.router.routerDelegate.removeListener(_onRoute);
    widget.router.routerDelegate.addListener(_onRoute);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  void _onRoute() {
    if (!_changing) return;
    if (_isThere) {
      _arrived = true;
    } else if (_arrived) {
      setState(() => _changing = false);
    }
  }

  void _change() {
    widget.router.go(serverPath);
    setState(() {
      _changing = true;
      _arrived = _isThere;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tooOld = ref.watch(tooOldProvider);
    final server = ref.watch(serverTooOldProvider);
    if (_changing || (tooOld == null && server == null)) return widget.child;
    return tooOld != null
        ? TooOldScreen(tooOld, onChangeServer: _change)
        : ServerTooOldScreen(server!, onChangeServer: _change);
  }
}

/// Says that this app is too old for its server, and what to do. In a browser that is to load the page again. On a phone
/// it is to install the newer app, or to go to another server.
class TooOldScreen extends ConsumerStatefulWidget {
  const TooOldScreen(this.tooOld, {super.key, required this.onChangeServer});

  final AppTooOld tooOld;
  final VoidCallback onChangeServer;

  @override
  ConsumerState<TooOldScreen> createState() => _TooOldScreenState();
}

class _TooOldScreenState extends ConsumerState<TooOldScreen> {
  bool _pressed = false;

  void _refresh(BrowserPage page) {
    if (_pressed) return;
    _pressed = page.reload();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final page = ref.watch(browserPageProvider);
    final origin = ref.watch(serverOriginProvider);
    return StopScreen(
      title: texts.tooOldTitle,
      words: [
        texts.tooOldVersions(own: widget.tooOld.own, needed: widget.tooOld.needed),
        if (page.canReload)
          texts.tooOldRefresh
        else ...[
          texts.tooOldInstall,
          if (origin != null) texts.serverCurrent(host: Uri.parse(origin).authority),
        ],
      ],
      keys: [
        if (page.canReload)
          ArcadeButton(
            id: 'too-old.refresh',
            label: texts.newVersionRefresh,
            variant: ButtonVariant.primary,
            onPressed: () => _refresh(page),
          )
        else
          ArcadeButton(id: 'too-old.server', label: texts.serverChange, onPressed: widget.onChangeServer),
      ],
    );
  }
}

/// Says that the server is too old for this app, and who can upgrade it. The app carries on by itself when the server
/// answers with a newer version: [ServerHealth] asks when the app comes to the front, and "Try again" asks at once.
class ServerTooOldScreen extends ConsumerStatefulWidget {
  const ServerTooOldScreen(this.version, {super.key, required this.onChangeServer});

  /// The server's version.
  final String version;
  final VoidCallback onChangeServer;

  @override
  ConsumerState<ServerTooOldScreen> createState() => _ServerTooOldScreenState();
}

class _ServerTooOldScreenState extends ConsumerState<ServerTooOldScreen> {
  bool _asking = false;

  Future<void> _tryAgain() async {
    if (_asking) return;
    setState(() => _asking = true);
    await ref.read(serverHealthProvider.notifier).askAgain();
    if (mounted) setState(() => _asking = false);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final canReload = ref.watch(browserPageProvider).canReload;
    final origin = ref.watch(serverOriginProvider);
    return StopScreen(
      title: texts.serverTooOldTitle,
      words: [
        texts.serverTooOldVersions(server: widget.version, needed: oldestServer),
        texts.serverTooOldUpgrade,
        if (!canReload && origin != null) texts.serverCurrent(host: Uri.parse(origin).authority),
      ],
      keys: [
        ArcadeButton(
          id: 'server-too-old.retry',
          label: texts.sessionRetry,
          variant: ButtonVariant.primary,
          busy: _asking,
          onPressed: _tryAgain,
        ),
        if (!canReload)
          ArcadeButton(id: 'server-too-old.server', label: texts.serverChange, onPressed: widget.onChangeServer),
      ],
    );
  }
}
