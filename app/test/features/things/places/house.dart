/// The places of a household as the server writes them. The id of a place is its name in small letters.
library;

import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support.dart';

Map<String, Object?> place(String name, [String? parent]) => {
  'id': name.toLowerCase(),
  'name': name,
  'parent_id': ?parent,
};

final home = place('Home');

/// Home, four rooms, a cupboard in the garage and a shelf in it.
final house = [
  home,
  place('Kitchen', 'home'),
  place('Garage', 'home'),
  place('Cupboard', 'garage'),
  place('Shelf', 'cupboard'),
  place('Attic', 'home'),
  place('Garden', 'home'),
];

const listPlaces = 'GET /api/v1/places';

/// The server's list of places, which a test changes as the server would.
class PlacesOnServer {
  PlacesOnServer(this.core, [List<Map<String, Object?>>? places]) : all = [...places ?? house] {
    core.server.handlers[listPlaces] = (_) => json(200, all);
  }

  final Core core;
  List<Map<String, Object?>> all;

  /// Puts the places of [ids] in that order, and gives them back as the contract does.
  List<Map<String, Object?>> reorder(List<String> ids) {
    final moved = [for (final id in ids) all.firstWhere((place) => place['id'] == id)];
    all = [...all.where((place) => !ids.contains(place['id'])), ...moved];
    return moved;
  }

  void rename(String id, String name) => all = [
    for (final place in all) place['id'] == id ? {...place, 'name': name} : place,
  ];

  /// Something changed elsewhere.
  Future<void> signal() async {
    core.socket.say('places.changed');
    await core.wait();
  }
}

/// What was sent to [request], one body for each time.
List<Object?> bodiesOf(Core core, String request) => [
  for (final options in core.server.sent)
    if ('${options.method} ${options.path}' == request) bodyOf(options),
];

Object? bodyOf(RequestOptions options) => switch (options.data) {
  final String text => jsonDecode(text),
  final body => jsonDecode(jsonEncode(body)),
};

List<String> idsIn(RequestOptions options) =>
    ((bodyOf(options)! as Map<String, Object?>)['place_ids']! as List<Object?>).cast();

/// What a screen reader was told from now on.
List<String> listenToWords(WidgetTester tester) {
  final said = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (message) async {
    final map = message! as Map<Object?, Object?>;
    if (map['type'] == 'announce') said.add('${(map['data']! as Map<Object?, Object?>)['message']}');
    return null;
  });
  addTearDown(() => messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, null));
  return said;
}

bool isFocused(WidgetTester tester, String id) =>
    tester.getSemantics(byId(id)).getSemanticsData().flagsCollection.isFocused == Tristate.isTrue;

/// Goes to a control with the Tab key.
Future<void> tabTo(WidgetTester tester, String id) async {
  for (var i = 0; i < 80; i++) {
    if (isFocused(tester, id)) return;
    await tab(tester);
  }
  fail('$id never took the focus');
}

EditableText _editable(WidgetTester tester, String field) =>
    tester.widget(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)));

String valueOf(WidgetTester tester, String field) => _editable(tester, field).controller.text;

/// Its request is on its way.
bool isReadOnly(WidgetTester tester, String field) => _editable(tester, field).readOnly;

Future<void> typeIn(WidgetTester tester, String field, String text) async {
  await tester.enterText(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)), text);
  await tester.pump();
}
