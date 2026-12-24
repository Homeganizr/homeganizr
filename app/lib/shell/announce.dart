import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Says [text] to a screen reader, after what it is saying now. Nothing shows on the screen.
void announce(BuildContext context, String text) =>
    SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context)).ignore();
