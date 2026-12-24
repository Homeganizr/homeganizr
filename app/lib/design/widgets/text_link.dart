import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/pressable.dart';
import '../theme.dart';
import 'task_card.dart' show LinkRing;

/// A link in the words of the page: bold, cyan and underlined.
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.id, required this.url, required this.onPressed, this.style});

  final String text;

  /// Its name for tests: `link.<id>`.
  final String id;

  /// The address that the browser shows and can open in a new tab. [onPressed] goes there inside the app.
  final String url;
  final VoidCallback onPressed;

  /// The text around it. Null: the small text.
  final TextStyle? style;

  /// A link in the middle of a sentence, for [ArcadeText.rich] and [Note.rich]. It stays in one piece: a long one that
  /// does not fit on the line starts on the next.
  static InlineSpan span(
    String text, {
    required String id,
    required String url,
    required VoidCallback onPressed,
    required TextStyle style,
  }) => WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: TextLink(text, id: id, url: url, onPressed: onPressed, style: style),
  );

  @override
  Widget build(BuildContext context) {
    final color = context.colors.stateLit;
    final style = (this.style ?? context.type.small).copyWith(color: color, fontWeight: FontWeight.w700);
    return Pressable(
      onPressed: onPressed,
      keys: PressKeys.link,
      selectable: true,
      semantics: (onTap) =>
          SemanticsProperties(identifier: 'link.$id', label: text, link: true, linkUrl: Uri.parse(url), onTap: onTap),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: ArcadeText(
          text,
          style: style,
          rule: TextRule(color, fromBaseline: 3 / style.fontSize!),
        ),
      ),
    );
  }
}
