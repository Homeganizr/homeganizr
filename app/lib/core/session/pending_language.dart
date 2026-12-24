import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../device/device.dart';
import '../l10n/language.dart';

/// A language that a member chose and that the server has not confirmed. It belongs to that member alone.
///
/// [after] is the version of the member that the session held at the choice. An older copy that comes late proves that
/// the server stored the choice only when its version is higher.
@immutable
class PendingLanguage {
  const PendingLanguage({required this.member, required this.language, required this.after});

  final String member;
  final String language;
  final int? after;
}

/// Keeps the choice on the device, so that a page that closes before the save arrives does not lose it. The React app
/// uses the same name and form.
class PendingLanguageStore {
  const PendingLanguageStore(this._storage);

  static const key = 'homeganizr.pending-language';
  final DeviceStorage _storage;

  PendingLanguage? read() {
    final stored = _storage.read(key);
    if (stored == null) return null;
    try {
      if (jsonDecode(stored)
          case {'member': final String member, 'language': final String language} && final Map<String, Object?> all
          when supportedLanguages.any((one) => one.languageCode == language)) {
        final after = all['after'];
        return PendingLanguage(member: member, language: language, after: after is int ? after : null);
      }
    } on FormatException {
      // Not ours.
    }
    return null;
  }

  void write(PendingLanguage pending) => _storage.write(
    key,
    jsonEncode({'member': pending.member, 'language': pending.language, 'after': ?pending.after}),
  );

  void clear() => _storage.remove(key);
}
