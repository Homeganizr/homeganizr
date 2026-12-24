import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Says [text] to a screen reader, for something that changed without a move of the focus ("Kitchen added."). The same
/// sentence asked for twice is said twice. An [alert] interrupts what is being read.
///
/// It is said after the next frame. A browser hears it from inside the dialog that is open, and loses it when that dialog
/// goes: one that is closing has left the page by then.
///
/// A sentence that stands on the screen as a note needs no call: `NoteRegion` says it.
void announce(String text, {bool alert = false}) {
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      if (view == null) return;
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          text,
          TextDirection.ltr,
          assertiveness: alert ? Assertiveness.assertive : Assertiveness.polite,
        ),
      );
    })
    ..ensureVisualUpdate();
}
