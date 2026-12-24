const _plain = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥ',
  'i': 'ìíîïĩīĭį',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľ',
  'n': 'ñńņň',
  'o': 'òóôõöōŏő',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťț',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
};

final _letters = {
  for (final MapEntry(key: letter, value: accented) in _plain.entries)
    for (final rune in accented.runes) rune: letter.codeUnitAt(0),
};

/// The text without capitals and accents, so that a search for "etagere" finds "Étagère". For a search only: never show
/// it.
String fold(String text) => String.fromCharCodes([
  for (final rune in text.toLowerCase().runes)
    // An accent can also be a character of its own, after its letter.
    if (rune < 0x300 || rune > 0x36f) _letters[rune] ?? rune,
]);
