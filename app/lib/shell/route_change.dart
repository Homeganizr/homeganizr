import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../core/l10n/l10n.dart';
import '../design/base/input_modality.dart';
import '../design/base/page_text.dart';
import '../design/design.dart';

/// On every change of screen, the title of the document follows the heading of the page and the focus moves to it, so
/// that a keyboard and a screen reader know that the screen changed. The first screen leaves the focus where it is.
///
/// It also puts the focus back on the heading when the control that had it goes away or is disabled, and nothing else
/// took it. A screen that knows a better place (the next row of a list) asks for the focus itself, after the frame.
///
/// It stands once around the whole app. A page tells it its heading with [ScreenHeading].
class RouteChange extends StatefulWidget {
  const RouteChange({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  State<RouteChange> createState() => _RouteChangeState();
}

class _RouteChangeState extends State<RouteChange> {
  final _headings = <_ScreenHeadingState>[];
  String? _path;
  String? _title;

  /// Whether a first heading was shown. Before that the app is still opening, also when the gate leads to sign-in.
  bool _opened = false;

  /// A new screen is open, and its heading has not had the focus yet.
  bool _wanted = false;

  /// What had the focus when the screen changed.
  FocusNode? _before;

  /// What has the focus now.
  FocusNode? _held;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
    widget.router.routerDelegate.addListener(_onRoute);
  }

  @override
  void didUpdateWidget(RouteChange old) {
    super.didUpdateWidget(old);
    if (old.router == widget.router) return;
    old.router.routerDelegate.removeListener(_onRoute);
    widget.router.routerDelegate.addListener(_onRoute);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    widget.router.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  /// The page itself has the focus when a control loses it (`PageScroll`). A screen reader finds nothing there.
  void _onFocus() {
    final before = _held;
    final now = _held = FocusManager.instance.primaryFocus;
    if (before == null || before is FocusScopeNode || before == now) return;
    // The focus left on purpose, as after a tap beside a field.
    if ((before.context?.mounted ?? false) && before.canRequestFocus) return;
    final heading = _headings.where((heading) => heading.isOnTop).lastOrNull;
    if (_wanted || heading == null || PageFocus.of(heading.context) != now) return;
    heading.takeFocus(scroll: false);
    // With a mouse, the page stays where it is.
    if (!InputModality.instance.keyboard.value) return;
    // A list that knows a better place takes the focus after this frame. The page must not jump to the top before that.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => scheduleMicrotask(heading.showIfFocused))
      ..ensureVisualUpdate();
  }

  /// Another part of the same address (a filter) is the same screen.
  void _onRoute() {
    final path = widget.router.routerDelegate.currentConfiguration.uri.path;
    if (path == _path) return;
    _wanted = _opened;
    _path = path;
    _before = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.ensureVisualUpdate();
    _changed();
  }

  /// A heading came, went or changed its words. The page is complete at the end of the frame, and the controls that
  /// ask for the focus from the start have it a moment later.
  void _changed() => WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_follow));

  void _follow() {
    if (!mounted) return;
    final heading = _headings.where((heading) => heading.isOnTop).lastOrNull;
    _opened = _opened || heading != null;
    if (heading?.widget.title != _title) setState(() => _title = heading?.widget.title);
    if (!_wanted || heading == null) return;
    _wanted = false;
    final focused = FocusScope.of(heading.context).focusedChild;
    // The new screen gave the focus to one of its own controls.
    if (focused != null && !focused.skipTraversal && focused != _before) return;
    heading.takeFocus();
  }

  @override
  Widget build(BuildContext context) => _RouteChangeScope(
    state: this,
    child: Title(
      title: switch (_title) {
        final page? => context.l10n.appTitleWithPage(page: page),
        null => context.l10n.appTitle,
      },
      color: context.colors.surfacePage,
      child: widget.child,
    ),
  );
}

class _RouteChangeScope extends InheritedWidget {
  const _RouteChangeScope({required this.state, required super.child});

  final _RouteChangeState state;

  @override
  bool updateShouldNotify(_RouteChangeScope old) => false;
}

/// The first heading of a screen. Its [title] is in the title of the document, and it takes the focus when the screen
/// opens, unless a control of the screen asked for it (`autofocus`).
///
/// `ShellHead` has it. A screen without a `ShellHead` puts it around its own heading, once.
class ScreenHeading extends StatefulWidget {
  const ScreenHeading({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  /// Moves the focus to the heading of the screen that is open, for when the control that had it has gone.
  static void focusOn(BuildContext context) => context
      .getInheritedWidgetOfExactType<_RouteChangeScope>()
      ?.state
      ._headings
      .where((heading) => heading.isOnTop)
      .lastOrNull
      ?.takeFocus();

  @override
  State<ScreenHeading> createState() => _ScreenHeadingState();
}

class _ScreenHeadingState extends State<ScreenHeading> {
  final _node = FocusNode(debugLabel: 'heading of the screen', skipTraversal: true);
  _RouteChangeState? _app;
  ModalRoute<Object?>? _route;

  bool get isOnTop => _route?.isCurrent ?? true;

  void takeFocus({bool scroll = true}) {
    _node.requestFocus();
    if (scroll) context.findRenderObject()?.showOnScreen();
  }

  void showIfFocused() {
    if (mounted && _node.hasPrimaryFocus) context.findRenderObject()?.showOnScreen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    if (_app != null) return;
    // A test can show a page alone.
    _app = context.getInheritedWidgetOfExactType<_RouteChangeScope>()?.state;
    _app?._headings.add(this);
    _app?._changed();
  }

  @override
  void didUpdateWidget(ScreenHeading old) {
    super.didUpdateWidget(old);
    if (old.title != widget.title) _app?._changed();
  }

  @override
  void dispose() {
    _app?._headings.remove(this);
    _app?._changed();
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusTarget(node: _node, child: widget.child);
}
