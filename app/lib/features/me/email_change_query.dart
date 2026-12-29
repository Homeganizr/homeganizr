import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'email_change_query.g.dart';

/// The change of email that waits for its link, if there is one. A link runs out without a message, so it is read again
/// whenever the window comes back to the front.
@riverpod
class MyEmailChange extends _$MyEmailChange with Query<EmailChangeState> {
  @override
  Answer<EmailChangeState> build() => query(rereadOn: {LiveEvent.emailChange});

  @override
  Future<EmailChangeState> read(HomeganizrApi api, CancelToken cancel) =>
      api.session.getMyEmailChange(cancelToken: cancel);
}
