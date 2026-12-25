import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/device/window.dart';
import '../core/l10n/l10n.dart';
import '../core/l10n/language.dart';
import '../core/routing/router.dart';
import '../design/design.dart';
import 'stop_screen.dart';

/// Shows [CrashScreen] in the place of the whole app when a part of it fails to draw. It stands once around the app.
class CrashBoundary extends ConsumerStatefulWidget {
  const CrashBoundary({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CrashBoundary> createState() => _CrashBoundaryState();
}

class _CrashBoundaryState extends ConsumerState<CrashBoundary> {
  late final ErrorWidgetBuilder _builderBefore;
  late final FlutterExceptionHandler? _onErrorBefore;
  bool _crashed = false;

  @override
  void initState() {
    super.initState();
    _builderBefore = ErrorWidget.builder;
    _onErrorBefore = FlutterError.onError;
    // A widget that fails to build.
    ErrorWidget.builder = (_) {
      _crash();
      return const SizedBox.shrink();
    };
    // A failure in the layout or the painting has no widget to replace. A debug run also reports a row that is too wide
    // this way, which is no crash.
    FlutterError.onError = (details) {
      _onErrorBefore?.call(details);
      if (kReleaseMode && details.library == 'rendering library') _crash();
    };
  }

  @override
  void dispose() {
    ErrorWidget.builder = _builderBefore;
    FlutterError.onError = _onErrorBefore;
    super.dispose();
  }

  /// After the frame: the tree is being built now.
  void _crash() {
    if (_crashed) return;
    _crashed = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) setState(() {});
      })
      ..ensureVisualUpdate();
  }

  /// Where there is no page to load again, the app starts again from its first screen.
  void _restart() {
    ref.invalidate(routerProvider);
    setState(() => _crashed = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_crashed) return widget.child;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: arcadeTheme(),
      locale: ref.watch(currentLanguageProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Not `home`: a navigator would put its own address in the place of the page's, and "Reload" would load that one.
      builder: (_, _) => CrashScreen(onRestart: _restart),
    );
  }
}

/// The apology. It stands outside the router and the frame, because either can be what failed.
class CrashScreen extends ConsumerStatefulWidget {
  const CrashScreen({super.key, required this.onRestart});

  final VoidCallback onRestart;

  @override
  ConsumerState<CrashScreen> createState() => _CrashScreenState();
}

class _CrashScreenState extends ConsumerState<CrashScreen> {
  bool _pressed = false;

  void _leave(bool Function() load) {
    if (_pressed) return;
    _pressed = true;
    if (!load()) widget.onRestart();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final page = ref.read(browserPageProvider);
    return StopScreen(
      title: texts.crashFallbackTitle,
      keys: [
        ArcadeButton(
          id: 'crash.reload',
          label: texts.crashFallbackReload,
          variant: ButtonVariant.primary,
          onPressed: () => _leave(page.reload),
        ),
        ArcadeButton.link(
          id: 'crash.now',
          label: texts.crashFallbackBackToNow,
          url: '/now',
          onPressed: () => _leave(() => page.open('/now')),
        ),
      ],
    );
  }
}
