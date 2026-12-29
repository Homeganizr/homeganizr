import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'me_writes.dart';

part 'time_format_save.g.dart';

/// The save of the time format. It belongs to the session, not to the screen: leaving Me and coming back shows it
/// still busy, or why it was refused. [words] are the server's own, if it gave any.
typedef TimeFormatSaveState = ({bool busy, bool failed, String? words});

@Riverpod(keepAlive: true)
class TimeFormatSave extends _$TimeFormatSave {
  static const TimeFormatSaveState _idle = (busy: false, failed: false, words: null);

  @override
  TimeFormatSaveState build() {
    ref.watch(sessionNumberProvider);
    return _idle;
  }

  /// One press, one request: nothing happens while one is on its way.
  Future<void> choose(TimeFormat format) async {
    if (state.busy) return;
    state = (busy: true, failed: false, words: null);
    switch (await ref.read(meWritesProvider).timeFormat(format)) {
      case Done():
        state = _idle;
      case Refused(:final words):
        state = (busy: false, failed: true, words: words);
      // Another session has begun with a state of its own.
      case Dropped():
    }
  }
}
