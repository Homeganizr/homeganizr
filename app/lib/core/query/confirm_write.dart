import 'package:flutter/widgets.dart';

import '../../design/design.dart';
import 'write.dart';

/// `showConfirmation` for a write. The dialog stays open while the request is on its way, and when it is refused: it
/// then shows the server's words, or [failedText] when there are none. It closes when the write is done or dropped.
///
/// Answers true only when the write is done.
Future<bool> confirmWrite(
  BuildContext context, {
  required String id,
  required String barLabel,
  required String title,
  required String text,
  String? strong,
  required String keepLabel,
  required String confirmLabel,
  required String failedText,
  required Future<Outcome<Object?>> Function() send,
}) async {
  Outcome<Object?>? outcome;
  await showConfirmation(
    context,
    id: id,
    barLabel: barLabel,
    title: title,
    text: text,
    strong: strong,
    keepLabel: keepLabel,
    confirmLabel: confirmLabel,
    onConfirm: () async {
      final ended = outcome = await send();
      if (ended is Refused<Object?>) throw ended;
    },
    errorText: (error) => error is Refused<Object?> ? error.words ?? failedText : failedText,
  );
  return outcome is Done<Object?>;
}
