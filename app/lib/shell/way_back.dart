import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/routing/return_path.dart';
import '../core/session/session_epoch.dart';
import 'places.dart';

part 'way_back.g.dart';

/// Where the editor was opened from, so that Back, Cancel, Save and Delete return there with its search and filter.
///
/// It travels in the `extra` of the route, as plain JSON. The browser keeps it with the entry of its history, so it is
/// still there after the browser's Back and after a reload (`openedWithProvider`).
@immutable
class EditorOrigin {
  const EditorOrigin(this.from, {this.upcoming = false, this.tasks = false});

  /// The origin that the route carries: in its `extra`, or after a sign-in in its address. An address opened by hand has
  /// none: Now.
  factory EditorOrigin.of(GoRouterState state) => switch (state.uri.queryParameters[wayBackParameter]) {
    final back? when state.extra == null => EditorOrigin._inAddress(returnPath(back)),
    _ => EditorOrigin.read(state.extra),
  };

  factory EditorOrigin._inAddress(String back) {
    final path = Uri.parse(back).path;
    return EditorOrigin.read({
      'from': back,
      'upcoming': path == ShellPlace.upcoming.path,
      'tasks': path == ShellPlace.tasks.path,
    });
  }

  /// Anything that is not a way back that this app wrote is Now.
  @visibleForTesting
  factory EditorOrigin.read(Object? extra) => switch (extra) {
    {'from': final String from} when _isWayBack(from) => EditorOrigin(
      from,
      upcoming: extra['upcoming'] == true,
      tasks: extra['tasks'] == true,
    ),
    _ => const EditorOrigin('/now'),
  };

  /// It was the page of an item or of a place. A task saved for a later day shows there, with its next date.
  bool get _thing => _thingPage.hasMatch(from.split(RegExp('[?#]')).first);
  static final _thingPage = RegExp(
    r'^/things/(items/(?!new/?$)[^/]+|(?!(items|lists|scan)/?$)[^/]+)/?$',
    caseSensitive: false,
  );

  /// The address to return to, search included.
  final String from;

  /// It was Upcoming, or All tasks. A task saved for a later day shows there, so the editor returns there with it.
  final bool upcoming;
  final bool tasks;

  Map<String, Object?> toExtra() => {'from': from, if (upcoming) 'upcoming': true, if (tasks) 'tasks': true};

  static bool _isWayBack(String address) =>
      address.startsWith('/') &&
      !address.startsWith('//') &&
      Uri.tryParse(address) != null &&
      !_editor.hasMatch(address.split(RegExp('[?#]')).first);

  /// `/tasks/new` and `/tasks/<id>`. The editor never returns to itself.
  static final _editor = RegExp(r'^/tasks/[^/]+/?$', caseSensitive: false);
}

/// Opens the editor at [address] (`/tasks/new`, `/tasks/<id>`), and tells it where to return to. Every link to the
/// editor and every "Add task" key goes through here.
void openEditor(BuildContext context, String address) {
  final router = GoRouter.of(context);
  final here = router.state;
  // The second press of a double click finds the editor open already. The first one said where it came from.
  final origin = EditorOrigin._editor.hasMatch(here.uri.path)
      ? EditorOrigin.of(here)
      : EditorOrigin(
          '${here.uri}',
          upcoming: here.fullPath == ShellPlace.upcoming.path,
          tasks: here.fullPath == ShellPlace.tasks.path,
        );
  router.go(address, extra: origin.toExtra());
}

/// Leaves the editor for the screen that opened it. [savedFor] is the day from which a saved task shows on Now, when
/// that is not today: the editor then goes to Now, which says so ([takeSavedFor]), unless it was opened from Upcoming,
/// All tasks or the page of an item or a place, where such a task shows.
void returnFromEditor(BuildContext context, EditorOrigin origin, {String? savedFor}) {
  if (savedFor == null || origin.upcoming || origin.tasks || origin._thing) return context.go(origin.from);
  ProviderScope.containerOf(context, listen: false).read(savedDayProvider)._leave(savedFor);
  // With the filter that the editor was opened through.
  context.go(ShellPlace.now.addressFrom(Uri.parse(origin.from)));
}

/// Opens the page of an item at [address] from the editor, and tells it the way back to the task ([LeftEditor]). What was
/// typed in the editor and not saved is lost, as with every other way out of it.
void openItem(BuildContext context, String address) {
  final router = GoRouter.of(context);
  final here = router.state;
  // The second press of a double click finds the item open already.
  if (!EditorOrigin._editor.hasMatch(here.uri.path)) return;
  router.go(address, extra: {'editor': here.uri.path, 'origin': EditorOrigin.of(here).toExtra()});
}

/// The editor that a page was opened from, and where that editor itself leads back to. It travels as [EditorOrigin] does.
@immutable
class LeftEditor {
  const LeftEditor._(this.address, this._origin);

  /// Null when the page was not opened from the editor.
  static LeftEditor? of(GoRouterState state) => switch (state.extra) {
    {'editor': final String editor, 'origin': final Object origin} when EditorOrigin._editor.hasMatch(editor) =>
      LeftEditor._(editor, EditorOrigin.read(origin)),
    _ => null,
  };

  final String address;
  final EditorOrigin _origin;

  /// For the `extra` of the route to [address].
  Map<String, Object?> toExtra() => _origin.toExtra();
}

/// The day that the editor left for Now, once: the next call gives null, and so does a reload. Call it in `initState`.
String? takeSavedFor(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(savedDayProvider)._take();

/// What the editor leaves for Now. In memory only, and only for the session in which it was left.
class SavedDay {
  SavedDay(this._epoch);

  final SessionEpoch _epoch;
  String? _day;
  bool Function() _sameSession = () => false;

  void _leave(String day) {
    _day = day;
    _sameSession = _epoch.mark();
  }

  String? _take() {
    final day = _sameSession() ? _day : null;
    _day = null;
    return day;
  }
}

@Riverpod(keepAlive: true)
SavedDay savedDay(Ref ref) => SavedDay(ref.watch(sessionEpochProvider));
