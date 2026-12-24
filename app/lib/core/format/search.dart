import 'fold.dart';

/// Whether a name answers a search: ignoring case and accents, and forgiving one typing mistake.
bool matches(String name, String query) {
  final n = fold(name);
  final q = fold(query);
  if (n.contains(q)) return true;
  return q.length > 3 &&
      n
          .split(RegExp(r'\s+'))
          .any((word) => _near(word.length > q.length ? word.substring(0, q.length) : word, q) || _near(word, q));
}

/// One letter wrong, missing, extra, or two swapped.
bool _near(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  String from(String text, int at) => at >= text.length ? '' : text.substring(at);
  final swapped = i + 1 < a.length && i + 1 < b.length && a[i] == b[i + 1] && a[i + 1] == b[i];
  return from(a, i + 1) == from(b, i + 1) ||
      from(a, i + 1) == from(b, i) ||
      from(a, i) == from(b, i + 1) ||
      swapped && from(a, i + 2) == from(b, i + 2);
}
