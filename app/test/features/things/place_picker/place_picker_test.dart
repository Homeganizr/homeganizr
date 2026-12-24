import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart' show Place;
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/place_picker/place_picker.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../support.dart';

const _get = 'GET /api/v1/places';

Map<String, Object?> _place(String name, [String? parent]) => {
  'id': name.toLowerCase(),
  'name': name,
  'parent_id': ?parent,
};

final _house = [
  _place('Home'),
  _place('Garage', 'home'),
  _place('Cupboard', 'garage'),
  _place('Shelf', 'cupboard'),
  _place('Kitchen', 'home'),
];

/// What the picker answered. [closed] tells null from "still open".
class _Result {
  Place? place;
  bool closed = false;
}

/// Opens a picker over a screen of the app that has no places and no search of its own, with [places] on the server.
/// They are read before it opens, as on a screen of Things, or with [loaded] false only once it is open.
Future<_Result> _open(
  Core core,
  Future<Place?> Function(BuildContext context) open, {
  List<Object?>? places,
  String language = 'en',
  bool loaded = true,
}) async {
  core.server.handlers[_get] ??= (_) => json(200, places ?? _house);
  await openApp(core, '/now', me: member(language: language));
  if (loaded) {
    core.show(householdPlacesProvider);
    await core.wait();
    await core.wait();
    expect(core.container.read(householdPlacesProvider).data, isNotNull);
  }
  final result = _Result();
  unawaited(
    open(core.tester.element(find.byType(ShellPage))).then((place) {
      result
        ..place = place
        ..closed = true;
    }),
  );
  await core.wait();
  await core.wait();
  return result;
}

/// As the task editor does.
Future<Place?> Function(BuildContext) _choose(String? start) =>
    (context) => showPlacePicker(
      context,
      title: context.l10n.pickerChooseTitle,
      start: start,
      confirmLabel: (here) => here.parentId == null ? context.l10n.chipNoPlace : context.l10n.pickerChooseHere,
    );

Future<Place?> Function(BuildContext) _move(String id, Future<String?> Function(Place to) send) =>
    (context) => showPlaceMove(context, placeId: id, send: send);

Finder _row(String id) => byId('button.picker.place.$id');
Finder _step(String id) => byId('button.picker.path.$id');
final _confirm = byId('button.picker.confirm');
final _dialog = byId('dialog.picker');

extension on Core {
  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await wait(const Duration(milliseconds: 200));
  }

  Future<void> type(String text) async {
    await tester.enterText(find.byType(EditableText), text);
    await wait();
  }

  Future<void> press(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await wait();
  }

  bool isOn(Finder finder) => tester.getSemantics(finder).flagsCollection.isEnabled.toBoolOrNull() ?? false;
  bool hasFocus(Finder finder) => tester.getSemantics(finder).flagsCollection.isFocused.toBoolOrNull() ?? false;
}

Finder _chosen(String path) => find.text('Chosen: $path', findRichText: true);

void main() {
  setUpAll(loadFonts);

  for (final (name, size) in [('a phone', phone), ('a computer', computer)]) {
    screenTest('on $name it goes down and up one level at a time', (core) async {
      final spoken = <Object?>[];
      core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
        message,
      ) async {
        spoken.add(message);
        return null;
      });
      final result = await _open(core, _choose('garage'));
      expect(_chosen('Home › Garage'), findsOneWidget);
      expect(core.hasFocus(_step('garage')), isTrue);
      expect(_row('cupboard'), findsOneWidget);
      expect(_row('kitchen'), findsNothing);
      expectWordsApart(core.tester, within: _dialog);

      await core.tap(_row('cupboard'));
      expect(_chosen('Home › Garage › Cupboard'), findsOneWidget);
      expect(core.hasFocus(_step('cupboard')), isTrue);
      expect(spoken.toString(), contains('Home › Garage › Cupboard chosen.'));

      await core.tap(_row('shelf'));
      expect(find.text('No places inside Shelf.'), findsOneWidget);

      await core.tap(_step('home'));
      expect(_row('garage'), findsOneWidget);
      expect(_row('kitchen'), findsOneWidget);
      expect(find.text('No place'), findsOneWidget);
      await core.tap(_row('kitchen'));
      expect(find.text('Choose this place'), findsOneWidget);
      await core.tap(_confirm);
      expect(_dialog, findsNothing);
      expect(result.place!.id, 'kitchen');
      core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        null,
      );
    }, size: size);
  }

  screenTest('with the places already loaded, the focus goes to the place it opens at', (core) async {
    await _open(core, _choose('cupboard'));
    expect(core.hasFocus(_step('cupboard')), isTrue);
  });

  screenTest('with the places still loading, the focus goes to the place it opens at once they are there', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[_get] = held.call;
    await _open(core, _choose('cupboard'), loaded: false);
    expect(find.descendant(of: _dialog, matching: find.byType(LoadingLine)), findsOneWidget);
    expect(_step('cupboard'), findsNothing);
    while (held.waiting > 0) {
      held.answer(json(200, _house));
      await core.wait();
    }
    expect(core.hasFocus(_step('cupboard')), isTrue);
  });

  screenTest('a start that is not there opens Home, and two presses close only the sheet', (core) async {
    final result = await _open(core, _choose('gone'));
    expect(_chosen('Home'), findsOneWidget);
    await core.tester.tap(_confirm);
    await core.tester.tap(_confirm, warnIfMissed: false);
    await core.wait(const Duration(milliseconds: 200));
    expect(result.place!.id, 'home');
    expect(find.byType(ShellPage), findsOneWidget);
  });

  screenTest('the search looks in all places, forgives a mistake and shows the path', (core) async {
    await _open(core, _choose('garage'));
    await core.type('kitchne');
    expect(_row('kitchen'), findsOneWidget);
    expect(find.text('Home › Kitchen'), findsOneWidget);
    expect(_step('garage'), findsNothing);
    await core.tester.testTextInput.receiveAction(TextInputAction.unspecified);
    await core.press(LogicalKeyboardKey.enter);
    expect(_dialog, findsOneWidget, reason: 'Enter does nothing');
    await core.type('attic');
    expect(find.text('No place is called that.'), findsOneWidget);
    await core.type('shelf');
    await core.tap(_row('shelf'));
    expect(_chosen('Home › Garage › Cupboard › Shelf'), findsOneWidget);
    expect(core.hasFocus(_step('shelf')), isTrue);
  });

  screenTest('Escape empties the search first, then closes', (core) async {
    final result = await _open(core, _choose('garage'));
    await core.type('kit');
    await core.press(LogicalKeyboardKey.escape);
    expect(_dialog, findsOneWidget);
    expect(_row('cupboard'), findsOneWidget);
    await core.press(LogicalKeyboardKey.escape);
    expect(_dialog, findsNothing);
    expect(result.closed, isTrue);
    expect(result.place, isNull);
  });

  screenTest('Escape closes it after a press beside the search field too', (core) async {
    await _open(core, _choose('garage'));
    await core.tap(byId('field.picker.find'));
    await core.tester.tapAt(core.tester.getCenter(_chosen('Home › Garage')), kind: PointerDeviceKind.mouse);
    await core.wait();
    await core.press(LogicalKeyboardKey.escape);
    expect(_dialog, findsNothing);
  });

  screenTest('a move that cannot be made says why, and sends nothing', (core) async {
    var sent = 0;
    await _open(
      core,
      _move('cupboard', (_) async {
        sent++;
        return null;
      }),
      places: [
        ..._house,
        {'id': 'twin', 'name': 'cupboard', 'parent_id': 'kitchen'},
        for (var n = 1; n < 9; n++) _place('L$n', n == 1 ? 'home' : 'l${n - 1}'),
      ],
    );
    expect(find.text('MOVE CUPBOARD'), findsOneWidget);
    expect(find.text("Can't move here"), findsOneWidget);
    await core.tap(_row('cupboard'));
    expect(find.text("A place can't go inside itself."), findsOneWidget);
    expect(core.isOn(_confirm), isFalse);
    await core.tap(_step('home'));
    expect(core.isOn(_confirm), isTrue);
    await core.tap(_row('kitchen'));
    expect(find.text('Kitchen already has a place called Cupboard. Rename one first.'), findsOneWidget);
    await core.type('L8');
    await core.tap(_row('l8'));
    expect(find.text('That would make a path longer than 10 places.'), findsOneWidget);
    await core.tap(_confirm);
    expect(sent, 0);
    expect(_dialog, findsOneWidget);
  });

  screenTest('the place where it is already closes the sheet and sends nothing', (core) async {
    var sent = 0;
    final result = await _open(
      core,
      _move('cupboard', (_) async {
        sent++;
        return null;
      }),
    );
    await core.tap(_confirm);
    expect(result.closed, isTrue);
    expect(result.place, isNull);
    expect(sent, 0);
  });

  screenTest('one press is one request, and the keys are busy until the answer', (core) async {
    final answer = Completer<String?>();
    final sent = <String>[];
    final result = await _open(
      core,
      _move('cupboard', (to) {
        sent.add(to.id);
        return answer.future;
      }),
    );
    await core.tap(_step('home'));
    await core.tester.tap(_confirm);
    await core.tester.tap(_confirm);
    await core.wait(const Duration(milliseconds: 200));
    expect(core.isOn(_confirm), isFalse);
    expect(core.isOn(byId('button.picker.cancel')), isFalse);
    await core.press(LogicalKeyboardKey.escape);
    expect(_dialog, findsOneWidget);
    answer.complete(null);
    await core.wait();
    expect(_dialog, findsNothing);
    expect(sent, ['home']);
    expect(result.place!.id, 'home');
  });

  screenTest('a refusal of the server stays in the sheet until another level is chosen', (core) async {
    var fails = false;
    await _open(core, _move('cupboard', (_) async => fails ? throw StateError('no') : 'Server words.'));
    await core.tap(_step('home'));
    await core.tap(_confirm);
    expect(find.text('Server words.'), findsOneWidget);
    expect(core.isOn(_confirm), isTrue);
    await core.tap(_row('kitchen'));
    expect(find.text('Server words.'), findsNothing);
    fails = true;
    await core.tap(_confirm);
    expect(find.text('That did not work. Try again in a moment.'), findsOneWidget);
  });

  screenTest('a level deleted elsewhere falls back to the nearest place that is left', (core) async {
    var places = _house;
    core.server.handlers[_get] = (_) => json(200, places);
    final result = await _open(core, _choose('cupboard'));
    places = [_house[0], _house[1], _place('Shelf', 'garage'), _house[4]];
    core.socket.say('places.changed');
    await core.wait();
    await core.wait();
    expect(_chosen('Home › Garage'), findsOneWidget);
    expect(core.hasFocus(_step('garage')), isTrue);
    await core.tap(_confirm);
    expect(result.place!.id, 'garage');
  });

  screenTest('the sheet closes when the place that moves is deleted elsewhere', (core) async {
    var places = _house;
    core.server.handlers[_get] = (_) => json(200, places);
    final result = await _open(core, _move('kitchen', (_) async => null));
    places = _house.sublist(0, 4);
    core.socket.say('places.changed');
    await core.wait();
    await core.wait();
    expect(_dialog, findsNothing);
    expect(result.closed, isTrue);
    expect(find.byType(ShellPage), findsOneWidget);
  });

  screenTest('places that could not be read can be tried again', (core) async {
    core.server.handlers[_get] = (_) => refusal(500, 'internal');
    await _open(core, _choose(null), loaded: false);
    // The query tries again by itself first.
    await core.wait(const Duration(minutes: 1));
    final retry = byId('button.picker.retry');
    expect(retry, findsOneWidget);
    core.server.handlers[_get] = (_) => json(200, _house);
    await core.tap(retry);
    expect(_row('garage'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(320, 480), 2.0),
    (Size(812, 375), 1.0),
    (Size(375, 812), 2.0),
    (Size(600, 260), 1.0),
  ]) {
    screenTest('in ${size.width}x${size.height} with text x$scale the list scrolls under the search', (core) async {
      core.tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        core,
        _choose('garage'),
        language: 'fr',
        places: [..._house, for (var n = 0; n < 60; n++) _place('Boîte numéro $n des affaires de bricolage', 'garage')],
      );
      expect(core.tester.takeException(), isNull);
      final find = byId('field.picker.find');
      final before = core.tester.getTopLeft(find);
      final list = _row('cupboard');
      await core.tester.drag(list, const Offset(0, -150), warnIfMissed: false);
      await core.wait();
      expect(core.tester.getTopLeft(find), before);
      expect(core.tester.takeException(), isNull);
    }, size: size);
  }

  screenTest('it is a list with a row for each place, and Tab goes from the path to the rows to the keys', (
    core,
  ) async {
    await _open(core, _choose('home'));
    expect(core.tester.getSemantics(_row('garage')).label, 'Garage');
    final order = <String>[];
    for (var i = 0; i < 4; i++) {
      await tab(core.tester);
      final node = primaryFocus!.context!;
      order.add(node.findAncestorWidgetOfExactType<Semantics>()?.properties.identifier ?? '?');
    }
    expect(order, [
      'button.picker.place.garage',
      'button.picker.place.kitchen',
      'button.picker.cancel',
      'button.picker.confirm',
    ]);
    expect(find.byType(ArcadeDialog), findsOneWidget);
  });
}
