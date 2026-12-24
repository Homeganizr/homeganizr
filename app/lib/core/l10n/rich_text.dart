import 'package:flutter/widgets.dart';

/// The span for the text inside one tag, for example the `<b>` of "Signed in as <b>{{name}}</b>".
typedef TagBuilder = InlineSpan Function(List<InlineSpan> children);

/// The spans of a text with tags. [tags] says what each one becomes:
///
/// ```dart
/// Text.rich(TextSpan(children: richText(context.l10n.householdZoneLine(zone: zone), {
///   'b': (children) => TextSpan(style: bold, children: children),
/// })))
/// ```
///
/// The generated texts mark tags with private-use characters (tool/l10n.dart), so a value put into a text is never
/// read as a tag. A tag without a builder shows its text plainly.
List<InlineSpan> richText(String message, Map<String, TagBuilder> tags) {
  final stack = <(String?, List<InlineSpan>)>[(null, [])];
  var from = 0;
  for (final match in _mark.allMatches(message)) {
    if (match.start > from) stack.last.$2.add(TextSpan(text: message.substring(from, match.start)));
    from = match.end;
    final name = match[2]!;
    if (match[1] == '\uE000') {
      stack.add((name, []));
    } else if (stack.last.$1 == name) {
      final (_, children) = stack.removeLast();
      stack.last.$2.add(tags[name]?.call(children) ?? TextSpan(children: children));
    }
  }
  if (from < message.length) stack.last.$2.add(TextSpan(text: message.substring(from)));
  return [for (final (_, children) in stack) ...children];
}

/// A text with tags as plain words, for a place that takes no spans.
String plainText(String message) => message.replaceAll(_mark, '');

final _mark = RegExp('([\uE000\uE002])(\\w+)\uE001');
