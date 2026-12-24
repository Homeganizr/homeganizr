/// The address to open after a sign-in: [from], only when it is an address of this app, or else Now.
///
/// It can come from a link that somebody made up. So it has to start with one slash and hold no character that a
/// browser reads in another way: a backslash counts as a slash there, and tabs and line breaks are dropped.
String returnPath(String? from) {
  if (from == null || !from.startsWith('/') || from.contains(RegExp(r'[\\\x00-\x20\x7f]'))) return '/now';
  final uri = Uri.tryParse(from)?.normalizePath();
  if (uri == null || uri.hasScheme || uri.hasAuthority || uri.path.startsWith('//')) return '/now';
  return uri.toString();
}
