import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../frame_entries.dart';
import '../house/members_entries.dart' as members;
import '../password_field.dart';
import '../support.dart';
import 'form_steps.dart';

const _save = 'PATCH /api/v1/me/profile';
const _members = 'GET /api/v1/members';

void main() {
  setUpAll(loadFonts);

  Future<void> open(Core core) async {
    core.server.handlers[_members] = (_) => json(200, [members.sam, members.noor, members.lee]);
    await openApp(core, '/me', me: me());
    await core.wait();
  }

  bool isChosen(Core core, String colour) =>
      core.tester.getSemantics(byId('choice.profile.colour.$colour')).flagsCollection.isChecked == CheckedState.isTrue;
  Tristate enabled(Core core, String colour) =>
      core.tester.getSemantics(byId('choice.profile.colour.$colour')).flagsCollection.isEnabled;

  screenTest('it shows the name and the colour, and the colours of the others cannot be chosen', (core) async {
    await open(core);
    expect(typedIn(core, 'profile.name'), 'Sam');
    expect(isChosen(core, 'yellow'), isTrue);
    for (final (colour, state) in [
      ('magenta', Tristate.isTrue),
      ('yellow', Tristate.isTrue),
      ('violet', Tristate.isTrue),
      ('lime', Tristate.isFalse),
      ('sky', Tristate.isFalse),
    ]) {
      expect(enabled(core, colour), state, reason: colour);
    }
    expect(find.text("You can't choose a colour that another member has."), findsOneWidget);
  });

  screenTest('two presses and Enter send one request; the new name shows in the header at once', (core) async {
    final held = Held();
    await open(core);
    core.server.handlers[_save] = held.call;
    await typeIn(core, 'profile.name', '  Samantha ');
    await press(core, 'choice.profile.colour.violet');
    expect(core.server.count(_save), 0);
    saidIn(core.tester);
    await press(core, 'button.profile.save', times: 2);
    await enterIn(core, 'profile.name');
    expect(core.server.count(_save), 1);
    expect(isBusy(core, 'profile.save'), isTrue);
    expect(lastBody(core, 'PATCH'), {'name': 'Samantha', 'colour': 'violet'});

    final after = me(name: 'Samantha', version: 2);
    (after['member']! as Map<String, Object?>)['colour'] = 'violet';
    held.answer(json(200, after));
    await core.wait();
    expect(typedIn(core, 'profile.name'), 'Samantha');
    expect(isChosen(core, 'violet'), isTrue);
    expect(core.tester.getSemantics(byId('link.me')).label, 'Me, Samantha');
    await core.wait(const Duration(milliseconds: 100));
    expect(saidIn(core.tester), contains('Profile saved.'));
  });

  screenTest('only a colour that was chosen is sent', (core) async {
    await open(core);
    core.server.handlers[_save] = (_) => json(200, me(name: 'Sammy', version: 2));
    await typeIn(core, 'profile.name', 'Sammy');
    await press(core, 'button.profile.save');
    expect(lastBody(core, 'PATCH'), {'name': 'Sammy'});
  });

  screenTest('an empty name is not sent, and what the server says about a name stands at the field', (core) async {
    await open(core);
    core.server.handlers[_save] = (_) => refusal(422, 'invalid_name');
    await typeIn(core, 'profile.name', '   ');
    await press(core, 'button.profile.save');
    expect(core.server.count(_save), 0);
    expect(isFocused(core.tester, 'field.profile.name'), isTrue);
    expect(byId('note.field.profile.name'), findsOneWidget);

    await typeIn(core, 'profile.name', 'Sam\tuel');
    await press(core, 'button.profile.save');
    expect(core.server.count(_save), 1);
    expect(inPart('note.field.profile.name', 'Server words.'), findsOneWidget);
    expect(typedIn(core, 'profile.name'), 'Sam\tuel');
  });

  screenTest('a colour that somebody took meanwhile: the words of the server, and the list is read again', (
    core,
  ) async {
    await open(core);
    core.server.handlers[_save] = (_) => refusal(409, 'colour_taken');
    await press(core, 'choice.profile.colour.magenta');
    core.server.handlers[_members] = (_) =>
        json(200, [members.sam, members.listed('noor', 'Noor', colour: 'magenta'), members.lee]);
    await press(core, 'button.profile.save');
    expect(inPart('note.profile', 'Server words.'), findsOneWidget);
    expect(isChosen(core, 'yellow'), isTrue);
    expect(enabled(core, 'magenta'), Tristate.isFalse);
    expect(enabled(core, 'lime'), Tristate.isTrue);
  });

  screenTest('a name changed elsewhere takes the place of the old one, but not of what is being typed', (core) async {
    await open(core);
    core.socket.say('me.updated', {'me': me(name: 'Sammy', version: 2)});
    await core.wait();
    expect(typedIn(core, 'profile.name'), 'Sammy');
    await typeIn(core, 'profile.name', 'Samu');
    core.socket.say('me.updated', {'me': me(name: 'Samuel', version: 3)});
    await core.wait();
    expect(await typedOnIn(core, 'profile.name', 'Samue'), 'Samue');
  });

  screenTest('the name of another member changes on House without a reload', (core) async {
    core.server.handlers[_members] = (_) => json(200, [members.sam, members.noor]);
    await openApp(core, '/house', me: me());
    expect(find.text('Noor'), findsOneWidget);
    core.server.handlers[_members] = (_) => json(200, [members.sam, members.listed('noor', 'Noora')]);
    core.socket.say('members.changed');
    await core.wait();
    expect(find.text('Noora'), findsOneWidget);
    expect(find.text('Noor'), findsNothing);
  });

  test('every colour of the contract has a key', () => expect(MemberColor.values, hasLength(5)));
}
