import 'package:flutter/widgets.dart';

import 'segmented_control.dart';

/// The languages of the app by their code, each named in itself. So these words are the same in every language.
const languageNames = {'en': 'English', 'fr': 'Français', 'es': 'Español'};

/// The choice of the app's language: one key for each. The screen applies the choice.
class LanguageKeys extends StatelessWidget {
  const LanguageKeys({
    super.key,
    required this.legend,
    required this.value,
    required this.onChanged,
    this.small = false,
  });

  /// "Language". A screen reader hears it; it is not drawn.
  final String legend;

  /// The code of the language in use.
  final String value;
  final ValueChanged<String> onChanged;

  /// Small words on keys that are as tall as a field, for the form of a signed-out screen.
  final bool small;

  @override
  Widget build(BuildContext context) => SegmentedControl(
    id: 'language',
    legend: legend,
    hideLegend: true,
    small: small,
    tall: small,
    options: [for (final MapEntry(:key, :value) in languageNames.entries) SegmentedOption(key, value)],
    value: value,
    onChanged: onChanged,
  );
}
