import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/features/tasks/editor/schedule_preview_query.dart';

import '../../../core/support.dart';
import '../entries.dart' as sent;

const _preview = 'POST /api/v1/schedule/preview';

PreviewQuestion every(int n, {MissPolicy policy = MissPolicy.staysUntilHandled, String? time, String? lastDone}) =>
    PreviewQuestion(
      schedule: AfterCompletionInput(
        every: Every(n),
        unit: IntervalUnit.days,
        firstDue: lastDone == null ? '2026-12-02' : null,
        lastDone: lastDone,
      ),
      policy: policy,
      time: time,
      today: '2026-12-02',
    );

int _asked(RequestOptions request) => (jsonDecode(request.data as String) as Map<String, Object?>)['every']! as int;

void main() {
  final provider = plainScheduleProvider('t');
  PlainSchedule plain(Core core) => core.container.read(provider.notifier);
  String? sentence(Core core) => core.container.read(provider).data?.preview.sentence;

  Future<void> open(Core core) async {
    await core.open(me: member());
    core.socket.hello();
    core.show(provider);
    await core.wait();
  }

  void answerEach(Core core) =>
      core.server.handlers[_preview] = (request) => json(200, sent.preview('Every ${_asked(request)}.'));

  coreTest('nothing is asked before there is a question, and the first one is asked at once', (core) async {
    answerEach(core);
    await open(core);
    core.socket.say('tasks.changed');
    await core.wait(const Duration(seconds: 1));
    expect(core.server.count(_preview), 0);
    plain(core).ask(every(1, policy: MissPolicy.autoDiscard, time: '20:30'));
    await core.wait();
    expect(core.server.sent.last.queryParameters, {'taskId': 't', 'missPolicy': 'autoDiscard', 'timeOfDay': '20:30'});
    expect(sentence(core), 'Every 1.');
  });

  coreTest('typing sends one request, for the last change, and the earlier words stay meanwhile', (core) async {
    answerEach(core);
    await open(core);
    plain(core).ask(every(1));
    await core.wait();
    for (final n in [2, 3, 4]) {
      plain(core).ask(every(n));
      await core.wait(const Duration(milliseconds: 200));
    }
    // Neither a live message nor the window asks about a half-typed schedule.
    core.socket.say('tasks.changed');
    await core.wait();
    expect(core.server.count(_preview), 1);
    expect(sentence(core), 'Every 1.');
    await core.wait(const Duration(milliseconds: 100));
    expect(core.server.count(_preview), 2);
    expect(sentence(core), 'Every 4.');
  });

  coreTest('an answer about an earlier question is never shown', (core) async {
    final held = Held();
    core.server.handlers[_preview] = held.call;
    await open(core);
    plain(core).ask(every(1));
    await core.wait();
    plain(core).ask(every(2));
    held.answerAt(0, json(200, sent.preview('Old.')));
    await core.wait(const Duration(milliseconds: 300));
    expect(sentence(core), null);
    held.answerAt(1, json(200, sent.preview('New.')));
    await core.wait();
    expect(sentence(core), 'New.');
  });

  coreTest('a refusal stays until the next answer, and goes with an incomplete or another kind of schedule', (
    core,
  ) async {
    core.server.handlers[_preview] = (_) => refusal(422, 'invalid_schedule');
    await open(core);
    Object? failure() => core.container.read(provider).failure;
    plain(core).ask(every(1));
    await core.wait();
    expect(failure(), isNotNull);
    plain(core).ask(every(2));
    expect(failure(), isNotNull);
    plain(core).ask(every(2, lastDone: '2026-11-01'));
    expect(failure(), null);
    await core.wait(const Duration(milliseconds: 300));
    expect(failure(), isNotNull);
    plain(core).ask(null);
    expect(failure(), null);
    // Complete again: it does not wait.
    answerEach(core);
    plain(core).ask(every(5));
    await core.wait();
    expect(sentence(core), 'Every 5.');
    expect(failure(), null);
  });

  coreTest('it is asked again after a change of the tasks, of the language and of the time format', (core) async {
    answerEach(core);
    await open(core);
    plain(core).ask(every(1));
    await core.wait();
    core.socket.say('tasks.changed');
    await core.wait();
    expect(core.server.count(_preview), 2);
    core.socket.say('me.updated', {'me': member(version: 2, timeFormat: 'h24')});
    await core.wait();
    expect(core.server.count(_preview), 3);
    core.socket.say('me.updated', {'me': member(version: 3, timeFormat: 'h24', language: 'fr')});
    await core.wait();
    expect(core.server.count(_preview), 4);
    expect(core.server.sent.last.headers['Accept-Language'], 'fr');
  });
}
