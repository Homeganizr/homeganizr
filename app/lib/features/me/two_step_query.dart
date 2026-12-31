import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'two_step_query.g.dart';

/// Whether the member has two-step sign-in on, and how many recovery codes are left. Never a secret.
@riverpod
class MyTwoStep extends _$MyTwoStep with Query<TwoStep> {
  @override
  Answer<TwoStep> build() => query(rereadOn: {LiveEvent.me});

  @override
  Future<TwoStep> read(HomeganizrApi api, CancelToken cancel) => api.session.getMyTwoStep(cancelToken: cancel);
}
