/// [text] without the spaces at both ends, as the server drops them. Not `trim`: that also drops tabs and line breaks,
/// which the server must see so that it can refuse them.
String trimSpaces(String text) => text.replaceAll(_spacesAtTheEnds, '');

// The look-behind lets the end start once for each run of spaces, so that a long run is not read again and again.
final _spacesAtTheEnds = RegExp(r'^\p{Zs}+|(?<!\p{Zs})\p{Zs}+$', unicode: true);
