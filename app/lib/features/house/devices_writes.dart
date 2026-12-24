import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'devices_query.dart';

part 'devices_writes.g.dart';

@riverpod
DeviceWrites deviceWrites(Ref ref) => DeviceWrites(ref);

/// What a member does to their own devices.
class DeviceWrites {
  DeviceWrites(this._ref);
  final Ref _ref;

  Future<Outcome<void>> remove(String id) =>
      writeDelete(_ref, (api) => api.session.removeDevice(deviceId: id), after: _reread);

  Future<Outcome<void>> signOutOthers() => write(_ref, _signOutOthers, after: (_) => _reread());

  void _reread() => _ref.read(myDevicesProvider.notifier).reread();
}

/// Ends every session of the member but this one. The answer sets a new session cookie. A request without an answer is
/// given up after as long as a sign-out.
///
/// Missing here: until the answer has come, a `session.ended` in this window or in another tab of this browser must wait
/// before it asks the server who is signed in. The browser still sends the old cookie then, so the server would say
/// "nobody" and the member would land on the sign-in screen. The session gets that rule, with the notice to the other
/// tabs. Then this request goes through it.
Future<void> _signOutOthers(HomeganizrApi api) async {
  final cancel = CancelToken();
  final timer = Timer(Session.patience, cancel.cancel);
  try {
    await api.session.signOutOtherDevices(cancelToken: cancel);
  } finally {
    timer.cancel();
  }
}
