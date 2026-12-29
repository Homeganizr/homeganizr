import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'devices_query.g.dart';

/// The member's own devices, in the server's order: this one first. "Last used" moves without a live event, so the list
/// is also read each time the window comes back to the front.
@riverpod
class MyDevices extends _$MyDevices with Query<List<Device>> {
  @override
  Answer<List<Device>> build() => query(rereadOn: {LiveEvent.devices});

  @override
  Future<List<Device>> read(HomeganizrApi api, CancelToken cancel) async =>
      (await api.session.listDevices(cancelToken: cancel)).value;
}
