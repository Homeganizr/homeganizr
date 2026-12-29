import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'address_other.dart' if (dart.library.js_interop) 'address_web.dart' as address;

part 'email_links.g.dart';

/// The pages that a link in an email opens, with a secret token after "#".
const joinPath = '/join';
const resetPasswordPath = '/reset-password';
const confirmEmailPath = '/confirm-email';
const _paths = {joinPath, resetPasswordPath, confirmEmailPath};

/// The links from emails that this page holds, in memory only.
///
/// Each link belongs to one entry of the browser's history. That entry carries only a random id, so "Back" finds the
/// earlier link again. Nothing here prints a token.
class EmailLinks extends ChangeNotifier {
  final _tokens = <String, String>{};
  String? _path;
  String? _entry;

  static bool isLinkPage(String path) => _paths.contains(path);

  /// The id of the history entry that is on screen, when the page at [path] was opened by a link.
  String? entryAt(String path) => path == _path ? _entry : null;

  /// Keeps the token of the link that was just opened at [path], and answers with the id of its new entry.
  String open(String path, String fragment) {
    final random = Random.secure();
    // Never a counter: an entry outlives a reload, and its id may not fall on a link that was opened later.
    // Not `1 << 32`, which is 0 in a browser.
    final entry = [for (var i = 0; i < 4; i++) random.nextInt(0x100000000)].join('-');
    if (readToken(fragment) case final token?) _tokens[entry] = token;
    show(path, entry);
    return entry;
  }

  /// The browser is now at the history entry [entry], or at one without a link.
  void show(String path, String? entry) {
    // The page of a link stays as it is while another one takes its place.
    if (!isLinkPage(path) || (path == _path && entry == _entry)) return;
    _path = path;
    _entry = entry;
    notifyListeners();
  }

  /// Whether the link of [entry] can still be tried. Not when it had no token, when it was used or refused, or when the
  /// page was loaded again since.
  bool holds(String? entry) => _tokens.containsKey(entry);

  /// For the body of the request, and for nothing else.
  String? tokenOf(String entry) => _tokens[entry];

  /// The link was used, or the server cannot use it.
  void forget(String entry) {
    _tokens.remove(entry);
    notifyListeners();
  }
}

/// The token in [fragment], such as `#token=abc`. Null when there is none, more than one, or one of over 256
/// characters: such a link cannot be used.
@visibleForTesting
String? readToken(String fragment) {
  final List<String> tokens;
  try {
    tokens = Uri(query: fragment.replaceFirst('#', '')).queryParametersAll['token'] ?? const [];
  } on Object {
    // Not a valid address. The error would hold the fragment.
    return null;
  }
  if (tokens.length != 1) return null;
  final token = tokens.single;
  return token.isNotEmpty && token.runes.length <= 256 ? token : null;
}

final _links = EmailLinks();

/// Takes the token of a link off the address, now and each time a link is opened in this page. It replaces
/// `usePathUrlStrategy`. Call it first of all in `main`, before Flutter reads the address.
void takeEmailLinks() => address.takeEmailLinks(_links);

@Riverpod(keepAlive: true)
EmailLinks emailLinks(Ref ref) => _links;
