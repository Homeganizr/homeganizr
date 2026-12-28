import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/things/item_picker/items_field.dart';

import '../../support.dart';
import '../entries.dart' as sent;
import 'editor.dart';

void main() {
  setUpAll(loadFonts);

  for (final (size, name) in [(tallPhone, 'phone'), (tall, 'computer')]) {
    for (final language in ['en', 'fr', 'es']) {
      screenTest('every kind of schedule fits on the $name, in $language', size: size, (core) async {
        await core.openEditor(language: language);
        for (final kind in ['afterCompletion', 'calendar', 'oneOff']) {
          await core.press('choice.kind.$kind');
          expectWordsApart(core.tester);
        }
      });
    }
  }

  screenTest('a new task starts empty, and is posted as it is', size: tall, (core) async {
    core.server.handlers[postTask] = (_) => json(201, saved());
    final router = await core.openEditor(from: '/house');
    expect(core.typed('title'), '');
    expect(core.chosen('choice.kind.oneOff'), isTrue);
    expect(byId('section.history'), findsNothing);
    expect(byId('section.life'), findsNothing);
    await core.type('title', '  Mow  ');
    await core.type('notes', 'Behind the shed');
    await core.press('choice.mode.noDate');
    await core.press('choice.person.alex');
    await core.press('button.save');
    expect(core.body(postTask), {
      'title': '  Mow  ',
      'notes': 'Behind the shed',
      'schedule': sent.oneOff,
      'miss_policy': 'staysUntilHandled',
      'assignee_id': 'alex',
    });
    expect(addressOf(router), '/house');
  });

  screenTest('a day of the month that does not exist is named, not "how often"', size: tall, (core) async {
    await core.openEditor();
    await core.press('choice.kind.calendar');
    await core.press('select.pattern');
    await core.press('select.pattern.dayOfMonth');
    await core.type('day', '32');
    expect(find.text('Pick a day of the month from 1 to 31.'), findsOneWidget);
    expect(find.text('Fill in how often to see it in plain words.'), findsNothing);
  });

  for (final width in [375.0, 320.0]) {
    screenTest('at ${width.round()}px no weekday key is alone on its line', size: Size(width, 3600), (core) async {
      await core.openEditor();
      await core.press('choice.kind.calendar');
      await core.press('select.pattern');
      await core.press('select.pattern.weekdays');
      final keys = [
        for (final day in ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'])
          core.tester.getRect(byId('choice.weekdays.$day')),
      ];
      expect({for (final key in keys) key.top}, hasLength(1));
      expect(keys.last.right, lessThanOrEqualTo(width));
      expectWordsApart(core.tester);
    });
  }

  screenTest('without a title nothing is sent, and the note goes when it is typed', size: tall, (core) async {
    await core.openEditor();
    await core.press('button.save');
    const words = 'A task needs a title with at least one visible character.';
    expect(find.text(words), findsOneWidget);
    expect(core.hasFocus('title'), isTrue);
    expect(core.server.count(postTask), 0);
    await core.type('title', 'M');
    expect(find.text(words), findsNothing);
  });

  group('one request for', () {
    Future<Held> typedAndHeld(Core core) async {
      final answer = Held();
      core.server.handlers[postTask] = answer.call;
      await core.openEditor();
      await core.type('title', 'Mow');
      return answer;
    }

    screenTest('two presses', size: tall, (core) async {
      await typedAndHeld(core);
      await core.pressTwice('button.save');
      await core.press('button.save');
      expect(core.server.count(postTask), 1);
    });

    screenTest('Enter twice, then a press', size: tall, (core) async {
      final answer = await typedAndHeld(core);
      await core.enter();
      expect(core.hasFocus('title'), isTrue);
      await core.enter();
      await core.press('button.save');
      expect(core.server.count(postTask), 1);
      answer.answer(json(201, saved()));
      await core.settle();
      expect(core.server.count(postTask), 1);
    });
  });

  group('what is typed since the last frame', () {
    Future<Core> filled(Core core) async {
      core.server.handlers[postTask] = (_) => json(201, saved());
      await core.openEditor();
      await core.type('title', 'Mo');
      await core.press('choice.kind.afterCompletion');
      await core.press('toggle.time');
      await core.press('toggle.end');
      return core;
    }

    for (final (size, name) in [(tall, 'in the page'), (tallPhone, 'pinned')]) {
      screenTest('is saved by the key $name, whatever the field', size: size, (core) async {
        await filled(core);
        final [alex, save] = [
          for (final id in ['choice.person.alex', 'button.save']) core.tester.getCenter(byId(id)),
        ];
        // Each of these draws a frame before it types, none after: the last one is not drawn at the presses.
        await core.tester.enterText(core.field('title'), 'Mow');
        await core.tester.enterText(core.field('notes'), 'Front');
        await core.tester.enterText(core.field('every'), '3');
        await core.tester.enterText(core.field('firstDue'), '12/5/2026');
        await core.tester.enterText(core.field('time'), '20:30');
        await core.tester.enterText(core.field('end'), '3/4/2027');
        await core.tester.tapAt(alex);
        await core.tester.tapAt(save);
        await core.settle();
        final body = core.body(postTask);
        expect(body, {
          'title': 'Mow',
          'notes': 'Front',
          'schedule': {
            'kind': 'afterCompletion',
            'every': 3,
            'unit': 'months',
            'firstDue': '2026-12-05',
            'end': '2027-03-04',
          },
          'time_of_day': '20:30',
          'miss_policy': 'staysUntilHandled',
          'assignee_id': 'alex',
        });
      });
    }

    for (final (id, text, read) in [
      ('title', 'Mow', (Map<String, Object?> body) => body['title']),
      ('every', '3', (Map<String, Object?> body) => '${(body['schedule']! as Map)['every']}'),
      ('end', '3/4/2027', (Map<String, Object?> body) => (body['schedule']! as Map)['end']),
      ('time', '20:30', (Map<String, Object?> body) => body['time_of_day']),
    ]) {
      screenTest('is saved by Enter in $id', size: tall, (core) async {
        await filled(core);
        await core.type('time', '19:00');
        await core.type('end', '3/3/2027');
        await core.tester.enterText(core.field(id), text);
        await core.enter();
        expect(read(core.body(postTask)), id == 'end' ? '2027-03-04' : text);
      });
    }

    screenTest('is checked too: a title that was emptied is not sent', size: tall, (core) async {
      await filled(core);
      await core.type('time', '19:00');
      await core.type('end', '3/3/2027');
      await core.tester.enterText(core.field('title'), '');
      await core.enter();
      expect(core.server.count(postTask), 0);
      expect(core.words('section.what', 'A task needs a title with at least one visible character.'), findsOneWidget);
    });

    screenTest('holds two weekdays', size: tall, (core) async {
      core.server.handlers[postTask] = (_) => json(201, saved());
      await core.openEditor();
      await core.type('title', 'Bins');
      await core.press('choice.kind.calendar');
      await core.press('select.pattern');
      await core.press('select.pattern.weekdays');
      final keys = [
        for (final id in ['choice.weekdays.monday', 'choice.weekdays.friday', 'button.save'])
          core.tester.getCenter(byId(id)),
      ];
      for (final key in keys) {
        await core.tester.tapAt(key);
      }
      await core.settle();
      final rule = (core.body(postTask)['schedule']! as Map)['rule'] as Map;
      expect(rule['weekdays'], ['monday', 'friday']);
    });

    screenTest('and just after the press is still there after a refusal', size: tall, (core) async {
      final answer = Held();
      core.server.handlers[postTask] = answer.call;
      await core.openEditor();
      await core.type('title', 'Mow');
      await core.tester.testTextInput.receiveAction(TextInputAction.done);
      core.tester.testTextInput.enterText('Mow it');
      await core.settle();
      answer.answer(refusal(409, 'other'));
      await core.settle();
      final shown = core.typed('title');
      core.server.handlers[postTask] = (_) => json(201, saved());
      await core.press('button.save');
      expect(core.body(postTask)['title'], shown, reason: 'what is saved is what the field shows');
    });
  });

  screenTest('while the save is on its way nothing can be changed, and a refusal gives the form back', size: tall, (
    core,
  ) async {
    final answer = Held();
    core.server.handlers[postTask] = answer.call;
    await core.openEditor();
    await core.type('title', 'Mow');
    await core.press('button.save');
    await core.press('choice.person.alex');
    await core.press('choice.kind.calendar');
    expect(core.chosen('choice.person.alex'), isFalse);
    expect(core.chosen('choice.kind.oneOff'), isTrue);
    answer.answer(json(500, {'code': 'internal', 'message': 'Secret words.'}));
    await core.settle();
    expect(core.words('note.save', 'That did not work. Try again in a moment.'), findsOneWidget);
    expect(core.typed('title'), 'Mow');
    await core.press('button.save');
    expect(core.words('note.save', 'That did not work. Try again in a moment.'), findsNothing);
    expect(core.server.count(postTask), 2);
  });

  screenTest('a server that is busy for a moment says so in its own words', size: tall, (core) async {
    core.server.handlers[postTask] = (_) => refusal(503, 'unavailable');
    await core.openEditor();
    await core.type('title', 'Mow');
    await core.press('button.save');
    expect(core.words('note.save', 'Server words.'), findsOneWidget);
    expect(core.typed('title'), 'Mow');
  });

  screenTest('a save for a later day goes to Now, which can say so', size: tall, (core) async {
    core.server.handlers[postTask] = (_) => json(201, saved(showsFrom: '2026-12-12'));
    final router = await core.openEditor(from: '/house');
    await core.type('title', 'Mow');
    await core.press('button.save');
    expect(addressOf(router), '/now');
  });

  screenTest('a save that is answered after the member has left takes nobody anywhere', size: tall, (core) async {
    final answer = Held();
    core.server.handlers[postTask] = answer.call;
    final router = await core.openEditor(from: '/house');
    await core.type('title', 'Mow');
    await core.press('button.save');
    router.go('/upcoming');
    await core.settle();
    answer.answer(json(201, saved(showsFrom: '2026-12-12')));
    await core.settle();
    expect(addressOf(router), '/upcoming');
  });

  for (final key in ['link.back', 'link.cancel']) {
    screenTest('$key returns to where the editor was opened from', size: tall, (core) async {
      final router = await core.openEditor(from: '/tasks?q=mow&sort=az');
      await core.press(key);
      expect(addressOf(router), '/tasks?q=mow&sort=az');
    });
  }

  screenTest('a repeating task: what is missing is said at its field, then the whole rule is posted', size: tall, (
    core,
  ) async {
    core.server.handlers[postTask] = (_) => json(201, saved());
    await core.openEditor();
    await core.type('title', 'Mow');
    await core.press('choice.kind.afterCompletion');
    await core.type('every', '0');
    await core.press('button.save');
    expect(core.hasFocus('every'), isTrue);
    expect(core.server.count(postTask), 0);
    await core.type('every', '2');
    await core.press('toggle.end');
    await core.press('button.save');
    expect(core.words('section.when', 'Pick the day it ends, or switch the end off.'), findsOneWidget);
    await core.type('end', '3/4/2027');
    await core.press('button.save');
    expect(core.body(postTask)['schedule'], {
      'kind': 'afterCompletion',
      'every': 2,
      'unit': 'months',
      'firstDue': today,
      'end': '2027-03-04',
    });
  });

  screenTest('chosen weekdays: one is needed, and the policy follows the kind until it is touched', size: tall, (
    core,
  ) async {
    core.server.handlers[postTask] = (_) => json(201, saved());
    await core.openEditor();
    await core.type('title', 'Bins');
    await core.press('choice.kind.calendar');
    expect(core.chosen('choice.policy.autoDiscard'), isTrue);
    await core.press('choice.policy.staysUntilHandled');
    await core.press('choice.kind.oneOff');
    await core.press('choice.kind.calendar');
    expect(core.chosen('choice.policy.staysUntilHandled'), isTrue);
    await core.press('select.pattern');
    await core.press('select.pattern.weekdays');
    await core.press('button.save');
    expect(core.words('section.when', 'Pick at least one weekday.'), findsOneWidget);
    expect(core.server.count(postTask), 0);
    await core.press('choice.weekdays.friday');
    expect(core.words('section.when', 'Pick at least one weekday.'), findsNothing);
    await core.press('choice.weekdays.monday');
    await core.press('button.save');
    final body = core.body(postTask);
    expect(body['miss_policy'], 'staysUntilHandled');
    expect((body['schedule']! as Map)['rule'], {
      'pattern': 'weekdays',
      'every': 1,
      'weekdays': ['monday', 'friday'],
    });
  });

  for (final (code, field, at) in [
    ('invalid_title', null, 'title'),
    ('invalid_notes', null, 'notes'),
    ('invalid_schedule', 'oneOff.when.date', 'date'),
  ]) {
    screenTest('$code is said at the field, with the focus there', size: tall, (core) async {
      core.server.handlers[postTask] = (_) => json(422, {'code': code, 'message': 'Server words.', 'field': ?field});
      await core.openEditor();
      await core.type('title', 'Mow');
      await core.press('button.save');
      expect(core.words('section.${field == null ? 'what' : 'when'}', 'Server words.'), findsOneWidget);
      expect(core.hasFocus(at), isTrue);
    });
  }

  screenTest('on a phone the keys are at the foot of the window, and a refusal is scrolled into view', size: phone, (
    core,
  ) async {
    core.server.handlers[postTask] = (_) => json(409, {'code': 'other', 'message': 'Server words.'});
    await core.openEditor();
    expect(core.tester.getBottomLeft(byId('button.save')).dy, lessThan(phone.height));
    await core.type('title', 'Mow');
    await core.press('button.save');
    await core.wait(const Duration(seconds: 1));
    final note = core.tester.getRect(byId('note.save'));
    expect(note.bottom, lessThan(core.tester.getTopLeft(byId('button.save')).dy));
    expect(note.top, greaterThan(0));
  });

  screenTest('on a computer the box and the keys stay in view while the form scrolls, and take presses', (core) async {
    core.server.handlers[postTask] = (_) => json(409, {'code': 'other', 'message': 'Server words.'});
    await core.openEditor();
    await core.type('title', 'Mow');
    await core.press('choice.kind.calendar');
    final before = core.tester.getTopLeft(byId('button.save')).dy;
    await core.tester.ensureVisible(byId('section.who'));
    await core.wait(const Duration(seconds: 1));
    expect(core.tester.getTopLeft(byId('section.what')).dy, lessThan(0));
    expect(core.tester.getTopLeft(byId('button.save')).dy, inInclusiveRange(0, before));
    core.tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(700);
    await core.wait();
    await core.press('button.save');
    expect(core.words('note.save', 'Server words.'), findsOneWidget);
  });

  screenTest('on a computer the Tab key and a reader go through the form, then the keys beside it', size: tall, (
    core,
  ) async {
    await core.openEditor();
    final read = <String>[];
    void visit(SemanticsNode node) {
      if (node.isMergedIntoParent) return;
      final id = node.getSemanticsData().identifier;
      if (id.startsWith('section.') || id == 'button.save') read.add(id);
      node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach(visit);
    }

    var root = core.tester.getSemantics(byId('heading.page'));
    while (root.parent != null) {
      root = root.parent!;
    }
    visit(root);
    expect(read.where((id) => id != 'section.plain'), [
      'section.what',
      'section.when',
      'section.policy',
      'section.who',
      'section.task-places',
      'section.task-items',
      'section.task-steps',
      'button.save',
    ]);

    core.tester.widget<ItemsField>(find.byType(ItemsField)).focusNode.requestFocus();
    await core.wait();
    // The line that adds a step, its key, then the keys beside the form.
    for (var i = 0; i < 3; i++) {
      await core.tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await core.wait();
    }
    final save = core.tester.getRect(byId('button.save'));
    expect(save.contains(FocusManager.instance.primaryFocus!.rect.center), isTrue);
  });

  screenTest('the server says at once, at the field, that the last day it was done is wrong', size: tall, (core) async {
    await core.openEditor();
    await core.press('choice.kind.afterCompletion');
    core.server.handlers[previewPlain] = (_) =>
        json(422, {'code': 'invalid_schedule', 'message': 'Too early.', 'field': 'afterCompletion.lastDone'});
    await core.press('choice.start.lastDone');
    await core.type('lastDone', '1/1/2001');
    await core.wait(const Duration(seconds: 1));
    await core.settle();
    expect(core.words('section.when', 'Too early.'), findsOneWidget);
  });
}
