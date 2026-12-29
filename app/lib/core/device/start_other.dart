import 'dart:async';

import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../reminders/reminders.dart';
import '../reminders/reminders_other.dart';
import '../report_error.dart';
import '../server/app_version.dart';
import '../server/server_origin.dart';
import '../server/server_record.dart';
import 'device_other.dart';
import 'time_zones_other.dart';

/// Written at the first start. An uninstall takes it away, but on iOS not what [PhoneVault] holds.
const _installed = 'homeganizr.installed';

/// Reads once what the phone keeps, so that everything can be read without a wait afterwards. A part that fails is left
/// out: the app starts in any case.
FutureOr<List<Override>> readDevice() async {
  String? version;
  await Future.wait([
    _try(loadStored),
    _try(loadTimeZone),
    _try(() async => version = (await PackageInfo.fromPlatform()).version),
  ]);
  final record = await ServerRecord.open(
    const PhoneVault(),
    isInstalled: readStored(_installed) != null,
    markInstalled: () => storeNow(_installed, 'yes'),
  );
  return [
    serverRecordProvider.overrideWithValue(record),
    if (version case final version? when isVersion(version)) appVersionProvider.overrideWithValue(version),
    reminderDeviceProvider.overrideWithValue(PhoneReminders()),
  ];
}

/// The same for a refresh in the background. The app itself may run beside it and is the one that keeps the session, so
/// nothing is written here.
Future<List<Override>> readDeviceToRefresh() async {
  String? version;
  await Future.wait([_try(loadStored), _try(() async => version = (await PackageInfo.fromPlatform()).version)]);
  final record = await ServerRecord.open(
    const _VaultToRead(PhoneVault()),
    isInstalled: readStored(_installed) != null,
    markInstalled: () async {},
  );
  return [
    serverRecordProvider.overrideWithValue(record),
    if (version case final version? when isVersion(version)) appVersionProvider.overrideWithValue(version),
  ];
}

class _VaultToRead implements Vault {
  const _VaultToRead(this._vault);

  final Vault _vault;

  @override
  Future<String?> read() => _vault.read();

  @override
  Future<void> write(String text) async {}

  @override
  Future<void> erase() async {}
}

Future<void> _try(Future<void> Function() load) async {
  try {
    await load().timeout(const Duration(seconds: 5));
  } on Object catch (error) {
    reportError(error, 'start');
  }
}

/// The Keychain on iOS, and a file that a key of the Keystore encrypts on Android.
///
/// The item stays on this device: no backup restores it on another one, and iCloud does not carry it.
class PhoneVault implements Vault {
  const PhoneVault();

  static const _key = 'homeganizr.server';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String text) => _storage.write(key: _key, value: text);

  @override
  Future<void> erase() => _storage.delete(key: _key);
}
