/// In the editor's address after a sign-in: where the editor returns to. Anybody can write one, so read it through
/// [returnPath].
const wayBackParameter = 'back';

/// The address to open after a sign-in: [from], only when it is an address of this app, or else Now.
///
/// It can come from a link that somebody made up. So it has to start with one slash and hold no character that a
/// browser reads in another way: a backslash counts as a slash there, and tabs and line breaks are dropped. The same
/// holds for its path once it is decoded.
String returnPath(String? from) {
  const now = '/now';
  if (from == null || !from.startsWith('/') || from.contains(RegExp(r'[\\\x00-\x20\x7f]'))) return now;
  final uri = Uri.tryParse(from)?.normalizePath();
  if (uri == null || uri.hasScheme || uri.hasAuthority) return now;
  final path = _readable(uri);
  final isOurs =
      path != null && !path.startsWith('//') && !path.contains(RegExp(r'[\\\x00-\x1f\x7f]')) && path != '/signin';
  if (!isOurs) return now;
  return withoutToken(uri).toString();
}

/// The address that the browser shows, as the router can read it. Anybody can make up an address whose escapes stand for
/// no text (`%FF`); the router then draws nothing at all. Such a path leads to Now, and such a search is left out.
String readableAddress(String address) {
  final uri = address.startsWith('//') ? null : Uri.tryParse(address);
  if (uri == null) return '/now';
  if (_readable(uri) != null) return '${withoutToken(uri)}';
  final path = Uri(path: uri.path);
  return _readable(path) == null ? '/now' : '$path';
}

/// The path of [uri] in plain letters. Null when it, or the search, cannot be decoded.
String? _readable(Uri uri) {
  try {
    uri.queryParametersAll;
    return Uri.decodeComponent(uri.path);
  } on Object {
    // An ArgumentError for a broken escape, a FormatException for bytes that are no text.
    return null;
  }
}

/// [address] without its hash when that may hold a token: a secret goes into no other address, and so not into `from`.
Uri withoutToken(Uri address) {
  if (!address.hasFragment) return address;
  try {
    if (!Uri.decodeComponent(address.fragment).toLowerCase().contains('token')) return address;
  } on Object {
    // Nobody can say what it holds.
  }
  return address.removeFragment();
}
