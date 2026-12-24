import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Says to a screen reader what changed without the person moving the focus ("Kitchen added."). Keep one in the state of
/// a panel, dispose it there, and put one [AnnouncerRegion] in the panel.
///
/// A stand-in: the shared announcer of the app takes its place.
class Announcer extends ChangeNotifier {
  /// Long enough for the page to be drawn with the empty region, also right after a dialog has closed.
  static const _pause = Duration(milliseconds: 100);

  Timer? _timer;
  String _said = '';
  bool _disposed = false;

  /// What the region holds now.
  String get said => _said;

  /// The region is emptied first, so that the same words said twice are heard twice. After [dispose] it does nothing.
  void say(String text) {
    if (_disposed) return;
    _timer?.cancel();
    _set('');
    _timer = Timer(_pause, () => _set(text));
  }

  void _set(String text) {
    if (_said == text) return;
    _said = text;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Where the words of an [Announcer] are heard. Nothing shows and it takes no room. It is always in the page, so that a
/// screen reader is already listening.
class AnnouncerRegion extends StatelessWidget {
  const AnnouncerRegion(this.announcer, {super.key, required this.id});

  final Announcer announcer;

  /// Its name for tests: `said.<id>`, whose label is what was said.
  final String id;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 0,
    // A part of the page without a size is left out for a screen reader.
    child: OverflowBox(
      minWidth: 1,
      maxWidth: 1,
      minHeight: 1,
      maxHeight: 1,
      alignment: Alignment.topLeft,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        role: SemanticsRole.status,
        child: ListenableBuilder(
          listenable: announcer,
          builder: (context, _) => Semantics(
            container: true,
            identifier: 'said.$id',
            // A browser announces the change of a status by itself. A phone needs the live region.
            liveRegion: !kIsWeb,
            label: announcer.said,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    ),
  );
}
