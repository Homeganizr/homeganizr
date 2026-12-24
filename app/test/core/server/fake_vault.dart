import 'dart:async';
import 'dart:convert';

import 'package:homeganizr/core/server/server_record.dart';

/// The secure storage of a phone, in memory.
class FakeVault implements Vault {
  FakeVault([this.text]);

  String? text;

  /// "erase", or the names of what was written, in their order.
  final log = <String>[];
  bool broken = false;

  /// While set, each write waits for it.
  Completer<void>? slow;

  Map<String, Object?>? get held => switch (text) {
    null => null,
    final text => jsonDecode(text) as Map<String, Object?>,
  };

  Future<void> _reach() async {
    if (slow case final slow?) await slow.future;
    if (broken) throw StateError('the vault is broken: $text');
  }

  @override
  Future<String?> read() async {
    await _reach();
    return text;
  }

  @override
  Future<void> write(String text) async {
    await _reach();
    log.add((jsonDecode(text) as Map<String, Object?>).values.join(' '));
    this.text = text;
  }

  @override
  Future<void> erase() async {
    await _reach();
    log.add('erase');
    text = null;
  }
}
