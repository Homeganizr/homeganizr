import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'server_address.dart';

/// Where a phone keeps its one secret text. The platform encrypts it.
abstract interface class Vault {
  Future<String?> read();
  Future<void> write(String text);
  Future<void> erase();
}

/// The marks of one request: what it carried, so that its answer can be judged when it comes.
@immutable
class Carried {
  const Carried._(this.header, this._session, this._devices, this._secondStep, this._turn, this._move);

  /// The `Cookie` header, or null when there is nothing to carry.
  final String? header;
  final String? _session;
  final String? _devices;
  final String? _secondStep;
  final int _turn;

  /// Null when the request goes to another place than the server of the record.
  final int? _move;
}

/// What a phone knows of its server: the address, and the values of the cookies that a browser would keep.
///
/// - A value goes out only to the scheme, host and port that it came from. Another address starts an empty record.
/// - It is read once, at the start. After that the memory decides, and the vault follows in the same order.
/// - When the vault fails, the session lasts until the app stops.
/// - The cookie of the second step of a sign-in is in memory only. It goes with a new session and with another server.
/// - The server decides how long a session lasts, so the age of a cookie is not looked at.
///
/// No value is in a `toString`, an error or a log. The browser has its own cookies: there this stays empty.
class ServerRecord {
  ServerRecord([this._vault]);

  /// Opens the record of this installation. On iOS the vault outlives the app: without the mark of an installation, what
  /// it holds comes from an earlier one and is erased first. [allowHttp] is for development.
  static Future<ServerRecord> open(
    Vault vault, {
    required bool isInstalled,
    required Future<void> Function() markInstalled,
    bool allowHttp = kDebugMode,
  }) async {
    final record = ServerRecord(vault);
    try {
      if (isInstalled) {
        record._take(await vault.read().timeout(_patience), allowHttp: allowHttp);
      } else {
        await vault.erase().timeout(_patience);
        await markInstalled().timeout(_patience);
      }
    } on Object {
      // The vault cannot be read: it counts as empty. The error can hold a value, so it goes nowhere.
    }
    return record;
  }

  static const _patience = Duration(seconds: 10);
  static const _sessionName = 'homeganizr_session';
  static const _devicesName = 'homeganizr_devices';
  static const _secondStepName = 'homeganizr_second_step';

  /// The characters that a cookie value may have.
  static final _value = RegExp(r'^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,4096}$');

  final Vault? _vault;
  String? _origin;
  String? _session;
  String? _devices;

  /// Never in [_save].
  String? _secondStep;
  Future<void> _written = Future.value();
  int _turn = 0;
  int _move = 0;

  /// Told when the address changes. The provider of the address sets it.
  void Function()? onMoved;

  /// The address of the server, or null before the member has given one.
  String? get origin => _origin;

  /// Whether there is a session to end at this server.
  bool get hasSession => _session != null;

  /// Goes up when a session starts or ends. While it is the same, no answer has replaced the session.
  int get turn => _turn;

  /// For what is typed for this server: call it before you wait, and send only while the function that it returns says
  /// that the address has not changed since.
  bool Function() mark() {
    final move = _move;
    return () => _move == move;
  }

  /// Ends when the vault holds what the memory holds, or has failed.
  Future<void> get written => _written;

  /// Takes a new address. The record of the server before is erased first, unless it is the same server.
  void moveTo(String origin) {
    if (origin == _origin) return;
    _move += 1;
    _turn += 1;
    _session = null;
    _devices = null;
    _secondStep = null;
    _origin = origin;
    _then((vault) => vault.erase());
    _save();
    onMoved?.call();
  }

  /// What a request to [address] carries. Call it in the moment in which the request leaves.
  Carried carriedTo(Uri address) {
    if (!_isOurs(address)) return Carried._(null, null, null, null, _turn, null);
    final cookies = [
      if (_session case final value?) '${_named(_sessionName)}=$value',
      if (_devices case final value?) '${_named(_devicesName)}=$value',
      if (_secondStep case final value?) '${_named(_secondStepName)}=$value',
    ];
    return Carried._(cookies.isEmpty ? null : cookies.join('; '), _session, _devices, _secondStep, _turn, _move);
  }

  /// Takes the `Set-Cookie` headers of the answer to a request that carried [carried].
  ///
  /// A cleared session counts only when it is still the one of the request, and a new one only when no other session has
  /// started or ended meanwhile. So a late answer never replaces what is newer. The second step has the same two rules,
  /// and is over when a session starts.
  void hear(Carried carried, Iterable<String> setCookies) {
    if (carried._move != _move) return;
    var changed = false;
    for (final line in setCookies) {
      switch (_read(line)) {
        case (_sessionName, null) when _session != null && carried._session == _session:
          _session = null;
          changed = true;
        case (_sessionName, final value?) when value != carried._session && carried._turn == _turn:
          _session = value;
          _secondStep = null;
          _turn += 1;
          changed = true;
        case (_devicesName, null) when _devices != null && carried._devices == _devices:
          _devices = null;
          changed = true;
        case (_devicesName, final value?) when value != carried._devices:
          _devices = value;
          changed = true;
        case (_secondStepName, null) when carried._secondStep == _secondStep:
          _secondStep = null;
        case (_secondStepName, final value?) when carried._turn == _turn:
          _secondStep = value;
      }
    }
    if (changed) _save();
  }

  /// Whether another session has taken the place of the one that a request carried. "Not signed in" then says nothing
  /// about the session of now.
  bool hasReplaced(Carried carried) =>
      carried._move != _move || (_session != null && carried._session != null && carried._session != _session);

  /// The session is over. What makes this device a remembered one stays.
  void endSession() {
    _turn += 1;
    if (_session == null) return;
    _session = null;
    _save();
  }

  bool _isOurs(Uri address) {
    if (_origin == null || address.userInfo.isNotEmpty) return false;
    final scheme = switch (address.scheme) {
      'wss' => 'https',
      'ws' => 'http',
      final other => other,
    };
    if (scheme != 'https' && scheme != 'http') return false;
    final ours = Uri.parse(_origin!);
    // The port of `ws` and `wss` is known to `Uri` only when it is written.
    final port = address.hasPort ? address.port : (scheme == 'https' ? 443 : 80);
    return scheme == ours.scheme && address.host == ours.host && port == ours.port;
  }

  bool get _isSecure => _origin!.startsWith('https:');

  String _named(String name) => _isSecure ? '__Host-$name' : name;

  /// The name, without its prefix, and the value of a cookie that the app keeps. A null value clears it.
  (String, String?)? _read(String line) {
    final [pair, ...attributes] = line.split(';');
    final cut = pair.indexOf('=');
    if (cut < 0) return null;
    final written = pair.substring(0, cut).trim();
    final name = [_sessionName, _devicesName, _secondStepName].where((name) => _named(name) == written).firstOrNull;
    if (name == null) return null;
    final marks = {
      for (final attribute in attributes)
        if (attribute.split('=') case [final key, ...final rest]) key.trim().toLowerCase(): rest.join('=').trim(),
    };
    // What a browser asks of a name that starts with "__Host-".
    if (_isSecure && (!marks.containsKey('secure') || marks.containsKey('domain') || marks['path'] != '/')) return null;
    final value = pair.substring(cut + 1).trim();
    if (value.isEmpty || (int.tryParse(marks['max-age'] ?? '') ?? 1) <= 0) return (name, null);
    return _value.hasMatch(value) ? (name, value) : null;
  }

  void _take(String? text, {required bool allowHttp}) {
    if (text == null) return;
    if (jsonDecode(text) case {'origin': final String origin} && final Map<String, Object?> all) {
      if (readServerAddress(origin, allowHttp: allowHttp) case GoodAddress(origin: final read) when read == origin) {
        _origin = origin;
        String? value(String name) => switch (all[name]) {
          final String value when _value.hasMatch(value) => value,
          _ => null,
        };
        _session = value('session');
        _devices = value('devices');
      }
    }
  }

  void _save() {
    final text = jsonEncode({'origin': _origin, 'session': ?_session, 'devices': ?_devices});
    _then((vault) => vault.write(text));
  }

  /// One after the other, however slow, so that the vault ends with the last.
  void _then(Future<void> Function(Vault vault) work) {
    final vault = _vault;
    if (vault == null) return;
    _written = _written.then((_) => work(vault)).then((_) {}, onError: (Object _) {});
  }
}
