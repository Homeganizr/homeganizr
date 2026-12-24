import '../../core/format/fold.dart';

/// Whether a title contains what was typed, whatever the case and the accents. Nothing typed matches everything.
bool titleMatches(String title, String typed) => fold(title).contains(fold(typed.trim()));

/// The tasks by title, in the order of the alphabet of [language]. Titles that are the same but for case and accents
/// keep the server's order.
List<T> byTitle<T>(Iterable<T> tasks, String Function(T task) titleOf, String language) {
  final keyed =
      [for (final (index, task) in tasks.indexed) (key: _key(titleOf(task), language), index: index, task: task)]
        ..sort((a, b) {
          final order = a.key.compareTo(b.key);
          return order == 0 ? a.index.compareTo(b.index) : order;
        });
  return [for (final entry in keyed) entry.task];
}

final _space = RegExp(r'\s+');
final _sign = RegExp(r'[^\p{L}\p{N} ]', unicode: true);

/// A text whose plain order is the order of the alphabet: spaces, then signs, then digits, then letters. A browser's
/// `Intl` is not on every device, and the three languages of the app need no more than this.
String _key(String title, String language) {
  var text = title.toLowerCase();
  // In Spanish ñ is a letter of its own, after n.
  if (language == 'es') text = text.replaceAll('n\u0303', 'ñ').replaceAll('ñ', 'n\uffff');
  text = fold(text).replaceAll('œ', 'oe').replaceAll('æ', 'ae').replaceAll('ß', 'ss');
  return text.replaceAll(_space, ' ').replaceAllMapped(_sign, (sign) => sign[0] == '\uffff' ? '\uffff' : '!');
}
