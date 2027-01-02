// The generated client covers the whole contract, and a server that is newer than the app does not break it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/api/live_message.dart';

import '../../features/tasks/entries.dart' as sent;

const _me = {
  'version': 3,
  'member': {
    'id': '0191d1c0-0000-7000-8000-000000000001',
    'name': 'Ada',
    'email': 'ada@example.test',
    'colour': 'magenta',
    'language': 'fr',
    'time_format': 'h24',
    'owner': true,
  },
  'household': {'time_zone': 'Europe/Paris'},
};

void main() {
  final contract = File('../api/openapi.yaml').readAsStringSync();
  final generated = [
    for (final file in Directory('lib/core/api/gen').listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart') && !file.path.endsWith('.g.dart') && !file.path.endsWith('.freezed.dart'))
        file.readAsStringSync(),
  ].join('\n');

  test('every operation has a method', () {
    final operations = RegExp(r'operationId: (\w+)').allMatches(contract).map((m) => m[1]!).toList();
    expect(operations, isNotEmpty);
    for (final operation in operations) {
      expect(generated, contains(RegExp('> $operation\\(')), reason: operation);
    }
  });

  test('every schema has a type', () {
    final schemas = contract.substring(contract.indexOf('\n  schemas:\n'));
    final names = RegExp(r'^    (\w+):$', multiLine: true).allMatches(schemas).map((m) => m[1]!).toList();
    expect(names, containsAll(['WSMessage', 'Error', 'TaskSchedule']));
    for (final name in names) {
      // Dart has an Error of its own.
      final type = name == 'Error' ? 'Error2' : name;
      expect(generated, contains(RegExp('(class|enum)( const)? $type\\b')), reason: name);
    }
  });

  test('every live message type of the contract is known', () {
    final union = contract.substring(contract.indexOf('\n    WSMessage:'), contract.indexOf('\n    WSHello:'));
    final types = RegExp(r'^          ([\w.]+): "#', multiLine: true).allMatches(union).map((m) => m[1]!).toList();
    expect(types, hasLength(greaterThan(10)));
    for (final type in types) {
      final message = readLiveMessage(
        jsonEncode({'type': type, if (type == 'hello') 'version': '1.0.0', if (type == 'me.updated') 'me': _me}),
      );
      expect(message, isNotNull, reason: type);
      expect(message, isNot(isA<WSMessageUnknown>()), reason: type);
    }
  });

  test('a live message with a resource carries it', () {
    final message = readLiveMessage(jsonEncode({'type': 'me.updated', 'me': _me}));
    expect((message! as WSMeUpdated).me.member.language, Language.fr);
  });

  test('an unknown live message is told apart, and a broken one is dropped', () {
    expect(readLiveMessage('{"type":"garden.changed","x":1}'), isA<WSMessageUnknown>());
    for (final frame in ['', 'null', '[]', '{}', '{"type":1}', '{"type":"hello"}', '{"type":"me.updated","me":{}}']) {
      expect(readLiveMessage(frame), isNull, reason: frame);
    }
    expect(readLiveMessage([1, 2]), isNull);
  });

  group('a field that this build does not know is ignored', () {
    const news = {
      'news': {
        'x': [1],
      },
    };

    test('in every live message', () {
      final union = contract.substring(contract.indexOf('\n    WSMessage:'), contract.indexOf('\n    WSHello:'));
      final types = RegExp(r'^          ([\w.]+): "#', multiLine: true).allMatches(union).map((m) => m[1]!).toList();
      expect(types, hasLength(greaterThan(10)));
      for (final type in types) {
        final known = {'type': type, if (type == 'hello') 'version': '1.0.0', if (type == 'me.updated') 'me': _me};
        final message = readLiveMessage(jsonEncode({...known, ...news}));
        expect(message, allOf(isNotNull, isNot(isA<WSMessageUnknown>())), reason: type);
        expect(jsonDecode(jsonEncode(message)), known, reason: type);
      }
    });

    for (final (name, schedule) in <(String, Map<String, Object?>)>[
      (
        'calendar',
        {
          'kind': 'calendar',
          'from': '2026-12-05',
          'rule': {
            'pattern': 'weekdays',
            'every': 1,
            'weekdays': ['monday'],
            ...news,
          },
        },
      ),
      (
        'one-off',
        {
          'kind': 'oneOff',
          'when': {'mode': 'deadline', 'date': '2026-12-05', ...news},
        },
      ),
    ]) {
      test('in the $name schedule of a task, and in what the schedule holds', () {
        final task = Task.fromJson({
          ...sent.task('Water the plants', schedule: {...schedule, ...news}),
          ...news,
        });
        expect(task.title, 'Water the plants');
        // The app would otherwise send it back with the next change of the task.
        expect(jsonEncode(task.schedule), isNot(contains('news')));
        expect(jsonDecode(jsonEncode(task.schedule)), containsPair('kind', schedule['kind']));
      });
    }

    test('in every other shape', () {
      expect(generated, contains('disallowUnrecognizedKeys: false'));
      expect(generated, isNot(contains('disallowUnrecognizedKeys: true')));
      final readers = [
        for (final file in Directory('lib/core/api/gen').listSync(recursive: true).whereType<File>())
          if (file.path.endsWith('.g.dart')) file.readAsStringSync(),
      ].join('\n');
      expect(readers, contains('requiredKeys:'));
      expect(readers, isNot(contains('allowedKeys:')));
    });
  });

  test('an unknown enum value is kept, not refused', () {
    final colour = Me.fromJson({
      ..._me,
      'member': {...(_me['member']! as Map<String, Object?>), 'colour': 'teal'},
    }).member.colour;
    expect(colour, const MemberColourUnknown('teal'));
    expect(colour.toJson(), 'teal');
  });

  test('a field that is absent is null, and is not sent', () {
    final me = Me.fromJson(_me);
    expect(me.member.chosenTimeFormat, isNull);
    expect(jsonDecode(jsonEncode(me)), _me);
    expect(const UpdateMeRequest(language: Language.es).toJson(), {'language': 'es'});
  });

  test('a schedule is read as its own kind', () {
    final schedule = TaskSchedule.fromJson({
      'kind': 'calendar',
      'from': '2026-12-05',
      'rule': {
        'pattern': 'weekdays',
        'every': 1,
        'weekdays': ['monday'],
      },
    });
    expect((schedule as CalendarSchedule).rule, isA<WeekdaysRule>());
    expect(TaskSchedule.fromJson({'kind': 'lunar'}), isA<TaskScheduleUnknown>());
  });
}
