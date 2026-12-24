import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/lasting.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/things/items/counting.dart';

import 'entries.dart' as sent;
import 'support.dart';

const _items = 'GET /api/v1/places/garage/items';
const _bulbs = 'POST /api/v1/items/bulbs/quantity-changes';
const _fuses = 'POST /api/v1/items/fuses/quantity-changes';
const _signOut = 'DELETE /api/v1/session';

/// The window is hidden or closes.
late void Function() _leavePage;

void _test(String name, Future<void> Function(Core core) body) => itemsTest(
  name,
  body,
  overrides: [
    watchWindowProvider.overrideWithValue((leaving) {
      _leavePage = leaving;
      return () {};
    }),
  ],
);

void main() {
  setUpAll(loadFonts);

  /// What the server holds. The answers to counts do not change it: a test does.
  late Map<String, int> stored;

  ResponseBody list() =>
      json(200, sent.page([for (final MapEntry(:key, :value) in stored.entries) sent.item(key, quantity: value)]));

  Future<void> open(Core core, {String at = '/things/garage'}) async {
    stored = {'Bulbs': 2, 'Fuses': 7};
    core.server.handlers[_items] = (_) => list();
    await openApp(core, at, me: member());
  }

  ResponseBody counted(int quantity) => json(200, sent.item('Bulbs', quantity: quantity));

  Set<NotSaved> notSaved(Core core) => core.container.read(notSavedProvider);

  Counting queue(Core core) => core.container.read(countingProvider.notifier);

  List<Object?> deltas(Core core, String request) => [
    for (final (index, asked) in core.server.requests.indexed)
      if (asked == request) (jsonDecode(core.server.sent[index].data as String) as Map<String, Object?>)['delta'],
  ];

  Future<void> press(Core core, String key, [int times = 1]) async {
    for (var n = 0; n < times; n++) {
      await core.tester.tap(byId('button.$key'));
      await core.wait();
    }
  }

  void shows(Core core, String item, int quantity) =>
      expect(find.descendant(of: byId('quantity.$item'), matching: find.text('$quantity')), findsOneWidget);

  Finder note(String words) => find.descendant(of: byId('note.count'), matching: find.textContaining(words));

  _test('a run of presses shows at once, is announced, and is sent as one change after the last', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) {
      stored['Bulbs'] = 4;
      return counted(4);
    };
    core.tester.takeAnnouncements();
    await press(core, 'more.bulbs');
    await core.wait(const Duration(milliseconds: 500));
    await press(core, 'more.bulbs', 2);
    await press(core, 'fewer.bulbs');
    shows(core, 'bulbs', 4);
    expect(
      [for (final said in core.tester.takeAnnouncements()) said.message],
      ['Bulbs: 3', 'Bulbs: 4', 'Bulbs: 5', 'Bulbs: 4'],
    );
    await core.wait(const Duration(milliseconds: 650));
    expect(deltas(core, _bulbs), isEmpty);
    await core.wait(const Duration(milliseconds: 60));
    expect(deltas(core, _bulbs), [2]);
    expect(core.server.sent[core.server.requests.indexOf(_bulbs)].extra[lastsBeyondPage], isTrue);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [2]);
    shows(core, 'bulbs', 4);
  });

  _test('presses that add up to nothing send nothing', (core) async {
    await open(core);
    await press(core, 'more.bulbs');
    await press(core, 'fewer.bulbs');
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), isEmpty);
    shows(core, 'bulbs', 2);
  });

  _test('the count of another member shows between two presses, and neither is lost', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    await press(core, 'more.bulbs');
    stored['Bulbs'] = 5;
    core.socket.say('items.changed');
    await core.wait();
    shows(core, 'bulbs', 6);
    await press(core, 'more.bulbs');
    shows(core, 'bulbs', 7);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [2]);
    // A read while it is on its way may hold it already. It is not counted twice.
    stored['Bulbs'] = 7;
    core.socket.say('items.changed');
    await core.wait();
    shows(core, 'bulbs', 7);
    // Another member counts one more before the answer: the read after it brings the true number.
    stored['Bulbs'] = 8;
    held.answer(counted(7));
    await core.wait();
    shows(core, 'bulbs', 8);
  });

  _test('presses behind a change on its way are counted once, whatever the reads bring', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    stored['Bulbs'] = 3;
    core.socket.say('items.changed');
    await core.wait();
    shows(core, 'bulbs', 4);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [1], reason: 'one request at a time');
    held.answer(counted(3));
    await core.wait();
    expect(deltas(core, _bulbs), [1, 1]);
    shows(core, 'bulbs', 4);
    stored['Bulbs'] = 4;
    held.answer(counted(4));
    await core.wait();
    shows(core, 'bulbs', 4);
  });

  _test('a read that started before the answer does not take the count back', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) => counted(3);
    await press(core, 'more.bulbs');
    final reads = Held();
    core.server.handlers[_items] = reads.call;
    core.socket.say('items.changed');
    await core.wait(countQuiet);
    reads.answer(list());
    await core.wait();
    shows(core, 'bulbs', 3);
    stored['Bulbs'] = 9;
    reads.answerAll(list);
    await core.wait();
    shows(core, 'bulbs', 9);
  });

  _test('two items have a request each, and the note of one stays when the other is saved', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = (_) => refusal(409, 'quantity_out_of_range');
    core.server.handlers[_fuses] = held.call;
    await press(core, 'more.bulbs');
    await press(core, 'more.fuses');
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [1]);
    expect(deltas(core, _fuses), [1]);
    expect(note('Bulbs was not counted'), findsOneWidget);
    shows(core, 'bulbs', 2);
    held.answer(json(200, sent.item('Fuses', quantity: 8)));
    await core.wait();
    expect(note('Bulbs was not counted'), findsOneWidget);
    await press(core, 'more.fuses');
    expect(note('Bulbs'), findsNothing);
    await core.wait(countQuiet);
    held.answer(json(200, sent.item('Fuses', quantity: 9)));
  });

  for (final (status, code, words) in [
    (409, 'no_quantity', 'has no quantity any more'),
    (404, 'item_not_found', "isn't there any more"),
    (429, 'too_many_requests', 'may not have been saved'),
  ]) {
    _test('$code is said, and drops the presses behind it', (core) async {
      await open(core);
      final held = Held();
      core.server.handlers[_bulbs] = held.call;
      await press(core, 'more.bulbs');
      await core.wait(countQuiet);
      await press(core, 'more.bulbs', 3);
      shows(core, 'bulbs', 6);
      held.answer(refusal(status, code));
      await core.wait();
      expect(note(words), findsOneWidget);
      shows(core, 'bulbs', 2);
      await core.wait(countQuiet * 2);
      expect(deltas(core, _bulbs), [1]);
    });
  }

  _test('a lost connection is said, and nothing is sent again', (core) async {
    await open(core);
    await press(core, 'more.bulbs', 2);
    await core.wait(countQuiet);
    expect(note('may not have been saved'), findsOneWidget);
    shows(core, 'bulbs', 2);
    await core.wait(countQuiet * 2);
    expect(deltas(core, _bulbs), [2]);
  });

  _test('a request without an answer is given up after 15 seconds', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = Held().call;
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    await core.wait(countPatience - const Duration(seconds: 1));
    expect(note('Bulbs'), findsNothing);
    await core.wait(const Duration(seconds: 1));
    expect(note('may not have been saved'), findsOneWidget);
    shows(core, 'bulbs', 2);
    core.server.handlers[_bulbs] = (_) => counted(3);
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [1, 1]);
  });

  _test('a window that goes away sends the rest at once, beside the request on its way', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    await press(core, 'more.bulbs');
    _leavePage();
    // In the same moment: a page that closes runs nothing later.
    expect(deltas(core, _bulbs), [1]);
    await core.wait();
    await press(core, 'more.bulbs', 2);
    _leavePage();
    await core.wait();
    expect(deltas(core, _bulbs), [1, 2]);
    shows(core, 'bulbs', 5);
    held.answerAt(1, refusal(429, 'too_many_requests'));
    await core.wait();
    expect(note('may not have been saved'), findsOneWidget);
    stored['Bulbs'] = 3;
    held.answerAt(0, counted(3));
    await core.wait(countQuiet * 2);
    expect(deltas(core, _bulbs), [1, 2]);
    shows(core, 'bulbs', 3);
  });

  _test('leaving the screen sends what is pending, or right after the request on its way', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    core.server.handlers[_fuses] = (_) => json(200, sent.item('Fuses', quantity: 8));
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    await press(core, 'more.fuses');
    await core.tester.tap(byId('link.bulbs'));
    await core.wait();
    await core.wait();
    expect(deltas(core, _bulbs), [1]);
    expect(deltas(core, _fuses), [1]);
    held.answer(counted(3));
    await core.wait();
    expect(deltas(core, _bulbs), [1, 1]);
    held.answer(counted(4));
  });

  _test('a note that was seen goes when its screen is left', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) => refusal(429, 'too_many_requests');
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    expect(note('Bulbs'), findsOneWidget);
    await core.tester.tap(byId('link.bulbs'));
    await core.wait();
    await core.wait();
    expect(core.container.read(countingProvider), isNull);
    core.server.handlers[_signOut] = (_) => noContent();
    await core.done(core.session.signOut());
    expect(notSaved(core), isEmpty);
  });

  _test('a count that failed after its screen was left is possibly not saved, for the sign-in screen', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) => refusal(429, 'too_many_requests');
    await press(core, 'more.bulbs');
    await core.tester.tap(byId('link.bulbs'));
    await core.wait();
    await core.wait();
    expect(deltas(core, _bulbs), [1]);
    core.server.handlers[_signOut] = (_) => noContent();
    await core.done(core.session.signOut());
    expect(notSaved(core), {NotSaved.count});
  });

  _test('an ended session sends nothing, and the next member gets nothing of it', (core) async {
    await open(core);
    await press(core, 'more.bulbs');
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait();
    _leavePage();
    await core.wait(countQuiet * 2);
    expect(deltas(core, _bulbs), isEmpty);
    expect(core.container.read(countingProvider), isNull);
  });

  _test('another member signed in in this browser: the count of the last one is not sent as theirs', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'ana'));
    core.socket.say('session.ended');
    await core.wait();
    await core.wait();
    held.answer(refusal(429, 'too_many_requests'));
    await core.wait(countQuiet * 2);
    expect(deltas(core, _bulbs), [1]);
    expect(core.container.read(countingProvider), isNull);
    expect(core.container.read(itemCountsProvider), isEmpty);
    expect(notSaved(core), isEmpty);
  });

  _test('sign-out sends all counts first and waits for them, and for the presses made meanwhile', (core) async {
    await open(core);
    core.server.handlers[_signOut] = (_) => noContent();
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    core.server.handlers[_fuses] = (_) => json(200, sent.item('Fuses', quantity: 8));
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    final leaving = core.session.signOut();
    // Beside the one on its way, and not after a pause.
    expect(deltas(core, _bulbs), [1, 1]);
    await core.wait();
    await press(core, 'more.fuses');
    held
      ..answer(counted(3))
      ..answer(counted(4));
    await core.done(leaving);
    expect(deltas(core, _fuses), [1]);
    expect(core.server.requests.lastIndexOf(_signOut), greaterThan(core.server.requests.indexOf(_fuses)));
    expect(core.server.count(_signOut), 1);
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), isEmpty);
  });

  _test('sign-out waits 3 seconds for a count at most, which is then possibly not saved', (core) async {
    await open(core);
    core.server.handlers[_signOut] = (_) => noContent();
    core.server.handlers[_bulbs] = Held().call;
    await press(core, 'more.bulbs');
    final leaving = core.session.signOut();
    await core.wait(const Duration(milliseconds: 2900));
    expect(core.server.count(_signOut), 0);
    await core.wait(const Duration(milliseconds: 100));
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(notSaved(core), {NotSaved.count});
    await core.wait(countPatience);
    expect(deltas(core, _bulbs), [1]);
  });

  _test('a count that is refused at sign-out is possibly not saved, and does not stop it', (core) async {
    await open(core);
    core.server.handlers[_signOut] = (_) => noContent();
    core.server.handlers[_bulbs] = (_) => refusal(429, 'too_many_requests');
    await press(core, 'more.bulbs');
    await core.done(core.session.signOut());
    expect(core.server.count(_signOut), 1);
    expect(notSaved(core), {NotSaved.count});
  });

  _test('while the request that ends the session is on its way, a press counts nothing', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_signOut] = held.call;
    final leaving = core.session.signOut();
    await core.wait();
    expect(core.server.count(_signOut), 1);
    await press(core, 'more.bulbs');
    shows(core, 'bulbs', 2);
    _leavePage();
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), isEmpty);
    held.answer(noContent());
    await core.done(leaving);
    expect(notSaved(core), isEmpty);
  });

  _test('a session that ends during the wait sends nothing more, and the count is possibly not saved', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = Held().call;
    await press(core, 'more.bulbs');
    final leaving = core.session.signOut();
    await core.wait();
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.done(leaving);
    await core.wait(countPatience);
    expect(deltas(core, _bulbs), [1]);
    expect(core.server.count(_signOut), 0);
    expect(notSaved(core), {NotSaved.count});
  });

  _test('flushItem ends when nothing of that item is on its way', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_bulbs] = held.call;
    expect(await core.done(queue(core).flushItem('bulbs')), isTrue);
    await press(core, 'more.bulbs');
    await core.wait(countQuiet);
    await press(core, 'more.bulbs');
    bool? saved;
    unawaited(queue(core).flushItem('bulbs').then((all) => saved = all));
    await core.wait();
    held.answer(counted(3));
    await core.wait();
    expect(saved, isNull);
    expect(deltas(core, _bulbs), [1, 1]);
    held.answer(refusal(429, 'too_many_requests'));
    await core.wait();
    expect(saved, isFalse);
  });

  _test('Enter held down goes on counting, and is one change, sent after the release', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) => counted(6);
    await tabTo(core.tester, 'button.more.bulbs');
    await core.tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    for (var n = 0; n < 3; n++) {
      await core.tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await core.wait();
    }
    shows(core, 'bulbs', 6);
    await core.wait(countQuiet * 3);
    expect(deltas(core, _bulbs), isEmpty);
    await core.tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [4]);
  });

  _test('a key that is held when the focus leaves ends its run', (core) async {
    await open(core);
    core.server.handlers[_bulbs] = (_) => counted(4);
    await tabTo(core.tester, 'button.more.bulbs');
    await core.tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await core.tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [2]);
    await core.tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  });

  _test('a count stays between 0 and 9999', (core) async {
    await open(core);
    stored = {'Bulbs': 1, 'Fuses': 9999};
    core.socket.say('items.changed');
    await core.wait();
    core.server.handlers[_bulbs] = (_) => counted(0);
    await press(core, 'fewer.bulbs', 3);
    await press(core, 'more.fuses', 2);
    expect(queue(core).press('fuses', name: 'Fuses', quantity: 9999, by: 1), isNull);
    shows(core, 'bulbs', 0);
    await core.wait(countQuiet);
    expect(deltas(core, _bulbs), [-1]);
    expect(deltas(core, _fuses), isEmpty);
  });
}
