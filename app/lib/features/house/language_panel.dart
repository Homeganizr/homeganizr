import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../design/design.dart';
import 'settings_writes.dart';

/// "Language": one key for each language, named in that language.
class LanguagePanel extends ConsumerWidget {
  const LanguagePanel({super.key, required this.number});

  final int number;

  static const _names = {'en': 'English', 'fr': 'Français', 'es': 'Español'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    return Panel(
      id: 'language',
      number: number,
      title: texts.languageTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ArcadeSpace.s4,
        children: [
          ArcadeText(texts.languageNoteMember, style: context.type.bodyDim),
          SegmentedControl(
            id: 'language',
            legend: texts.languageLegend,
            hideLegend: true,
            value: ref.watch(currentLanguageProvider).languageCode,
            options: [for (final MapEntry(key: code, value: name) in _names.entries) SegmentedOption(code, name)],
            onChanged: (code) => unawaited(ref.read(settingsWritesProvider).language(code)),
          ),
        ],
      ),
    );
  }
}
