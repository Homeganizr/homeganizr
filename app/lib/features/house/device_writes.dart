import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'devices_query.dart';

part 'device_writes.g.dart';

@Riverpod(keepAlive: true)
DeviceWrites deviceWrites(Ref ref) => DeviceWrites(ref);

/// What a member does to their own devices.
class DeviceWrites {
  DeviceWrites(this._ref);
  final Ref _ref;

  Future<Outcome<void>> remove(String id) =>
      writeDelete(_ref, (api) => api.session.removeDevice(deviceId: id), after: _reread, busyWords: true);

  Future<Outcome<void>> signOutOthers() => write(
    _ref,
    (api) => _ref.read(sessionProvider.notifier).signOutOthers(() => _signOutOthers(api)),
    after: (_) => _reread(),
    busyWords: true,
  );

  void _reread() => _ref.read(myDevicesProvider.notifier).reread();
}

/// Ends every session of the member but this one. The answer sets a new session cookie. A request without an answer is
/// given up after as long as a sign-out.
Future<void> _signOutOthers(HomeganizrApi api) async {
  final cancel = CancelToken();
  final timer = Timer(Session.patience, cancel.cancel);
  try {
    await api.session.signOutOtherDevices(cancelToken: cancel);
  } finally {
    timer.cancel();
  }
}
