import 'package:flutter/widgets.dart';

/// Only a browser needs it: see `browser_text_web.dart`.
class BrowserText {
  BrowserText({
    required String id,
    required TextEditingController controller,
    required FocusNode node,
    required bool writes,
    required bool readOnly,
  });

  set readOnly(bool readOnly) {}
  void dispose() {}
}
