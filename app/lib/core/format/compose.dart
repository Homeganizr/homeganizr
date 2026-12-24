/// The letters that a combining accent makes, by the accent.
const _composed = {
  0x300: 'aàeèiìoòuùnǹ',
  0x301: 'aáeéiíoóuúyýcćlĺnńrŕsśzź',
  0x302: 'aâeêiîoôuûcĉgĝhĥjĵsŝwŵyŷ',
  0x303: 'aãeẽiĩoõuũnñ',
  0x304: 'aāeēiīoōuū',
  0x306: 'aăeĕgğiĭoŏuŭ',
  0x307: 'cċeėgġzż',
  0x308: 'aäeëiïoöuüyÿ',
  0x30a: 'aåuů',
  0x30b: 'oőuű',
  0x30c: 'cčdďeěnňrřsštťzž',
  0x326: 'sștț',
  0x327: 'cçgģkķlļnņrŗsştţ',
  0x328: 'aąeęiįuų',
};

final _pairs = {
  for (final MapEntry(key: accent, value: letters) in _composed.entries)
    for (final text in [letters, letters.toUpperCase()])
      for (var i = 0; i < text.length; i += 2) (text.codeUnitAt(i), accent): text.codeUnitAt(i + 1),
};

/// The text with each accent joined to its letter, as the server keeps a name: an "é" typed as "e" plus an accent
/// becomes one character. It knows the accented Latin letters; the rest stays as typed, and the server has the last
/// word.
String compose(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    final joined = out.isEmpty ? null : _pairs[(out.last, rune)];
    if (joined == null) {
      out.add(rune);
    } else {
      out.last = joined;
    }
  }
  return String.fromCharCodes(out);
}
