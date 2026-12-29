import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';

/// "Language": one key for each language, named in that language.
class LanguagePanel extends ConsumerWidget {
  const LanguagePanel({super.key, required this.number});

  final int number;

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
          LanguageKeys(
            legend: texts.languageLegend,
            value: ref.watch(currentLanguageProvider).languageCode,
            onChanged: (code) => unawaited(ref.read(sessionProvider.notifier).chooseLanguage(code)),
          ),
        ],
      ),
    );
  }
}
