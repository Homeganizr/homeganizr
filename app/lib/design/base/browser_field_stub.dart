import 'package:flutter/widgets.dart';

/// Only a browser needs it: see `browser_field_web.dart`.
class BrowserField {
  BrowserField({
    required String id,
    required String hint,
    required TextEditingController controller,
    required FocusNode node,
    required void Function(String text) onFilled,
  });

  void prepare() {}
  void dispose() {}
}

/// Takes over what a password manager put into the fields of the browser. A form with a password calls it first when it
/// is sent.
void readBrowserFields() {}
