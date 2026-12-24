import 'package:flutter/foundation.dart';

/// What a member typed as the address of their server, once it is read.
@immutable
sealed class TypedAddress {
  const TypedAddress();
}

/// An address to try. [origin] is in one form only, such as `https://home.example.org` or `https://home.local:8443`:
/// small letters, no slash at the end, and no port when it is the usual one.
final class GoodAddress extends TypedAddress {
  const GoodAddress(this.origin);
  final String origin;
}

/// It names no server.
final class NoAddress extends TypedAddress {
  const NoAddress();
}

/// It starts with `http://`, where a session would travel in the open.
final class OpenAddress extends TypedAddress {
  const OpenAddress();
}

final _scheme = RegExp('^([a-zA-Z][a-zA-Z0-9+.-]*)://');
final _name = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$');
final _numeric = RegExp(r'^(0x[0-9a-f]*|[0-9]+)$');

/// Reads what a member typed. An address without a scheme gets `https://`.
///
/// It refuses everything that is more than a server: a user name, a path, a search, a fragment. It also refuses a host
/// with letters outside ASCII, which can look like another host.
///
/// [allowHttp] is for development: it lets `http` through for this computer and for private networks, and nothing else.
TypedAddress readServerAddress(String typed, {bool allowHttp = kDebugMode}) {
  final text = typed.trim();
  // `Uri` corrects some of these by itself. Nothing is corrected here: what is odd is refused.
  if (text.isEmpty || text.length > 300 || text.contains(RegExp(r'[^\x21-\x7e]|[\\%@?#]'))) return const NoAddress();
  final scheme = _scheme.firstMatch(text)?[1]?.toLowerCase();
  if (scheme != null && scheme != 'https' && scheme != 'http') return const NoAddress();
  final uri = Uri.tryParse(scheme == null ? 'https://$text' : text);
  if (uri == null || (uri.path.isNotEmpty && uri.path != '/')) return const NoAddress();
  final int port;
  try {
    port = uri.port;
  } on FormatException {
    return const NoAddress();
  }
  final host = uri.host.toLowerCase();
  if (port < 1 || port > 65535 || !_isHost(host)) return const NoAddress();
  if (scheme == 'http' && !(allowHttp && _isNearby(host))) return const OpenAddress();
  return GoodAddress(uri.origin.toLowerCase());
}

bool _isHost(String host) {
  if (host.contains(':')) return true; // An IPv6 address, which `Uri` has checked.
  if (host.length > 253 || !_name.hasMatch(host)) return false;
  // "127.1" and "0x7f000001" are addresses in disguise.
  return !_numeric.hasMatch(host.split('.').last) || _ipv4(host) != null;
}

List<int>? _ipv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final numbers = [
    for (final part in parts)
      if (RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(part)) int.parse(part),
  ];
  return numbers.length == 4 && numbers.every((number) => number <= 255) ? numbers : null;
}

/// This computer, as the emulator of Android also names it, and private networks.
bool _isNearby(String host) {
  if (host == 'localhost' || host == '::1' || host.endsWith('.local')) return true;
  return switch (_ipv4(host)) {
    [127, _, _, _] || [10, _, _, _] || [192, 168, _, _] => true,
    [172, final second, _, _] => second >= 16 && second <= 31,
    _ => false,
  };
}
