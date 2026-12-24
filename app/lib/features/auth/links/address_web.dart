import 'dart:ui' show VoidCallback;

import 'package:flutter_web_plugins/url_strategy.dart';

import '../../../core/routing/return_path.dart';
import 'email_links.dart';

void takeEmailLinks(EmailLinks links) => setUrlStrategy(_LinkAddresses(links).._take());

/// The addresses of the app: paths, as `/now`, with the search and the hash.
///
/// Flutter's engine reads and writes the browser's history only through this object. So a token is off the address
/// before Flutter sees the address, and what Flutter writes later keeps the id of the link's entry (never the token).
class _LinkAddresses extends PathUrlStrategy {
  _LinkAddresses(this._links);

  static const _key = 'emailLink';

  final EmailLinks _links;
  static final _browser = BrowserPlatformLocation();

  String get _path => _pathOf(getPath());

  static String _pathOf(String address) => Uri.parse(address).path;

  /// Never the hash of a link from an email, nor any other that may hold a token.
  @override
  String getPath() {
    final address = readableAddress(super.getPath());
    final hash = _browser.hash;
    return hash.isEmpty || EmailLinks.isLinkPage(_pathOf(address)) ? address : readableAddress('$address$hash');
  }

  String? get _entry => switch (super.getState()) {
    {_key: final String entry} => entry,
    _ => null,
  };

  /// Reads the link that the address holds, and removes it from the address and from the history entry.
  void _take() {
    final path = _path;
    final fragment = _browser.hash;
    if (fragment.isEmpty || !EmailLinks.isLinkPage(path)) return _links.show(path, _entry);
    // Off the address before anything else can fail.
    super.replaceState(null, '', getPath());
    super.replaceState({_key: _links.open(path, fragment)}, '', getPath());
  }

  /// A link that is opened in the running page arrives here: a new entry with a fragment and without a state.
  @override
  VoidCallback addPopStateListener(void Function(Object? state) fn) => super.addPopStateListener((state) {
    _take();
    fn(state);
  });

  /// Without the id: the engine would keep a second copy of it.
  @override
  Object? getState() {
    final state = super.getState();
    if (state is! Map || !state.containsKey(_key)) return state;
    final rest = {...state}..remove(_key);
    return rest.isEmpty ? null : rest;
  }

  @override
  void pushState(Object? state, String title, String url) {
    super.pushState(state, title, url);
    _links.show(_pathOf(url), null);
  }

  /// The entry keeps its link as long as it shows the same page.
  @override
  void replaceState(Object? state, String title, String url) {
    final path = _pathOf(url);
    final entry = path == _path ? _entry : null;
    super.replaceState(entry == null ? state : {if (state is Map) ...state, _key: entry}, title, url);
    _links.show(path, entry);
  }
}
