import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Tells a screen reader something that has no place of its own on the screen.
void say(BuildContext context, String text) =>
    SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
