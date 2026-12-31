import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';

import 'agents_entries.dart' as agents;
import 'demo.dart';
import 'frame_entries.dart';
import 'house/members_entries.dart' show kim, noor, sam;
import 'me/devices_entries.dart';
import 'me/form_steps.dart';
import 'support.dart';
import 'things/pictures/support.dart' show FakePictureDevice;
import 'things/places/entries.dart' show house, listPlaces;

const _shared = 'This is switched off in the demo, because many people share it.';
const _noEmail = 'No email is sent from this demo.';
const _password = 'the old password';

/// The controls that a public demo refuses, by screen.
const _refused = {
  '/me': [
    'field.password.current',
    'button.password.save',
    'field.email.new',
    'button.email.send',
    'field.token.name',
    'button.token.create',
    'button.agents.address.copy',
    'button.devices.sign-out-others',
    'button.device.laptop.remove',
    'field.delete-account.password',
    'button.delete-account',
  ],
  '/house': [
    'field.member.name',
    'button.member.add',
    'button.member.make-owner.noor',
    'button.member.remove.noor',
    'button.invite.resend.kim',
    'button.invite.withdraw.kim',
    'button.time-zone.change',
    'toggle.agents',
  ],
  '/things/garage': ['button.picture.file'],
  '/things/items/new': ['button.picture.file'],
};

/// The notes in their place. The device list has one for its keys, and so has the list of members.
const _notes = {
  '/me': ['password', 'email', 'connect', 'token', 'devices', 'delete-account'],
  '/house': ['members', 'time-zone', 'agent-limits'],
  '/things/garage': ['picture'],
  '/things/items/new': ['picture'],
};

/// What stays usable.
const _open = {
  '/me': ['field.profile.name', 'button.token.revoke.id-Claude', 'button.me.sign-out'],
  '/house': ['button.agents.tools'],
  '/things/garage': <String>[],
  '/things/items/new': ['field.item.name', 'button.item.save'],
};

void _answer(Core core) => core.server.handlers.addAll({
  listPlaces: (_) => json(200, house),
  'GET /api/v1/members': (_) => json(200, [sam, noor]),
  'GET /api/v1/invites': (_) => json(200, [kim]),
  'GET /api/v1/devices': (_) => json(200, [here, laptop]),
  'GET /api/v1/agent-settings': (_) => json(200, agents.limits(off: ['delete_task'])),
  'GET /api/v1/agent-tokens': (_) => json(200, [agents.token('Claude')]),
  'GET /api/v1/agent-connections': (_) => json(200, const <Object?>[]),
  'GET /api/v1/me/email-change': (_) => json(200, const <String, Object?>{}),
});

void main() {
  setUpAll(loadFonts);

  for (final size in [phone, computer]) {
    for (final path in _refused.keys) {
      for (final kind in [null, 'store', 'public']) {
        // The owner has every key on House. On Me, only another member has the form that deletes the account.
        screenTest('$path of ${kind ?? 'a normal server'} at ${size.width}', size: size, (core) async {
          _answer(core);
          onDemo(core, kind);
          await openApp(core, path, me: me(owner: path != '/me'));
          await core.wait();
          final isPublic = kind == 'public';
          for (final id in _refused[path]!) {
            expect(byId(id), isPublic ? findsNothing : findsOneWidget, reason: id);
          }
          for (final what in _notes[path]!) {
            expect(byId('note.demo.$what'), isPublic ? findsOneWidget : findsNothing, reason: what);
          }
          for (final id in _open[path]!) {
            expect(byId(id), findsOneWidget, reason: id);
          }
          expect(find.text(_noEmail), path == '/house' && kind != null ? findsWidgets : findsNothing);
        });
      }
    }
  }

  screenTest('the shared text says why', (core) async {
    _answer(core);
    onDemo(core, 'public');
    await openApp(core, '/me', me: me());
    expect(core.tester.getSemantics(byId('note.demo.password')).label, _shared);
    // The owner cannot hand the household over either, so they are not sent to House for it.
    expect(core.tester.getSemantics(byId('note.demo.delete-account')).label, _shared);
    expect(byId('link.delete-account.house'), findsNothing);
  });

  screenTest('the owner of a public demo reads the limits for agents; another member has no note', (core) async {
    _answer(core);
    onDemo(core, 'public');
    await openApp(core, '/house', me: me());
    expect(inPart('section.agent-limits', 'Switched off: Delete a task.'), findsOneWidget);
    expect(inPart('section.agent-limits', 'Only the owner'), findsNothing);
    await press(core, 'button.agents.tools');
    expect(byId('toggle.agents.tool.get_now'), findsNothing);
  });

  screenTest('a member of a public demo who is not its owner sees House as on any server', (core) async {
    _answer(core);
    onDemo(core, 'public');
    await openApp(core, '/house', me: me(owner: false));
    for (final what in _notes['/house']!) {
      expect(byId('note.demo.$what'), findsNothing);
    }
    expect(inPart('section.agent-limits', 'Only the owner'), findsOneWidget);
  });

  group('a public demo takes no picture', () {
    final device = FakePictureDevice(hasCamera: true);
    final overrides = [pictureDeviceProvider.overrideWithValue(device)];

    screenTest('but removes one, and the focus goes to the note', overrides: overrides, (core) async {
      var there = true;
      core.server.handlers[listPlaces] = (_) => json(200, [
        for (final place in house)
          if (place['id'] == 'garage' && there)
            {
              ...place,
              'picture': {'id': 'p1', 'width': 1, 'height': 1},
            }
          else
            place,
      ]);
      core.server.handlers['DELETE /api/v1/places/garage/picture'] = (_) {
        there = false;
        return noContent();
      };
      onDemo(core, 'public');
      await openApp(core, '/things/garage', me: me());
      expect(byId('button.picture.camera'), findsNothing);
      await press(core, 'button.picture.remove');
      await press(core, 'button.picture.remove.confirm');
      await core.wait(const Duration(seconds: 1));
      expect(byId('button.picture.remove'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'choose a picture');
    });
  });

  group('no demo promises an email', () {
    screenTest('when an invite goes out, or goes out again', (core) async {
      _answer(core);
      onDemo(core, 'store');
      core.server.handlers['POST /api/v1/invites'] = (_) => json(201, kim);
      core.server.handlers['POST /api/v1/invites/kim/resend'] = (_) => json(200, kim);
      await openApp(core, '/house', me: me());
      expect(inPart('row.invite.kim', _noEmail), findsOneWidget);
      expect(find.textContaining('They will get an email'), findsNothing);
      await typeIn(core, 'member.name', 'Ada');
      await typeIn(core, 'member.email', 'ada@example.test');
      await typeIn(core, 'member.password', _password);
      saidIn(core.tester);
      await press(core, 'button.member.add');
      await core.wait(const Duration(milliseconds: 100));
      expect(saidIn(core.tester), contains('Ada invited. $_noEmail'));
      final resend = core.server.requests.length;
      await press(core, 'button.invite.resend.kim');
      await core.wait(const Duration(milliseconds: 100));
      expect(core.server.requests.skip(resend).where((request) => request.startsWith('POST')), hasLength(1));
    });

    screenTest('when the email changes', (core) async {
      _answer(core);
      onDemo(core, 'store');
      core.server.handlers['GET /api/v1/me/email-change'] = (_) => json(200, {
        'waiting': {'email': 'new@example.test', 'expires_at': '2099-12-05T12:00:00Z'},
      });
      await openApp(core, '/me', me: me());
      expect(inPart('section.email', _noEmail.replaceAll('.', ',')), findsNWidgets(2));
      expect(inPart('section.email', 'Check the mailbox'), findsNothing);
      expect(inPart('section.email', 'We will send a link'), findsNothing);
    });

    screenTest('when an account is deleted', (core) async {
      _answer(core);
      onDemo(core, 'store');
      core.server.handlers['POST /api/v1/me/deletion'] = (_) => noContent();
      await openApp(core, '/me', me: me(owner: false));
      await typeIn(core, 'delete-account.password', _password);
      await press(core, 'button.delete-account');
      await core.wait(const Duration(seconds: 1));
      expect(find.text('Your account is deleted. $_noEmail'), findsOneWidget);
    });
  });

  // Each has its words in the place where it was asked for, and no general line.
  group('the app does not know of the demo, and the server refuses', () {
    void refusalTest(
      String request,
      String path,
      String place,
      Future<void> Function(Core core) send, {
      bool owner = true,
    }) => screenTest(request, (core) async {
      _answer(core);
      core.server.handlers[request] = (_) => refusal(403, 'not_in_public_demo');
      await openApp(core, path, me: me(owner: owner));
      await core.wait();
      await send(core);
      await core.wait();
      expect(core.server.count(request), 1);
      expect(inPart(place, 'Server words.'), findsOneWidget);
      expect(find.textContaining('Try again in a moment'), findsNothing);
    });

    Future<void> confirm(Core core, String key, [String? id]) async {
      await press(core, 'button.$key');
      await press(core, 'button.${id ?? key}.confirm');
    }

    refusalTest('PUT /api/v1/me/password', '/me', 'note.password', (core) async {
      await typeIn(core, 'password.current', _password);
      await typeIn(core, 'password.next', 'a brand new one');
      await press(core, 'button.password.save');
    });
    refusalTest('POST /api/v1/me/email-change', '/me', 'note.email', (core) async {
      await typeIn(core, 'email.new', 'new@example.test');
      await typeIn(core, 'email.password', _password);
      await press(core, 'button.email.send');
    });
    refusalTest('POST /api/v1/me/deletion', '/me', 'note.delete-account', owner: false, (core) async {
      await typeIn(core, 'delete-account.password', _password);
      await press(core, 'button.delete-account');
    });
    refusalTest('POST /api/v1/agent-tokens', '/me', 'note.token.create', (core) async {
      await typeIn(core, 'token.name', 'Claude');
      await typeIn(core, 'token.password', _password);
      await press(core, 'button.token.create');
    });
    refusalTest(
      'POST /api/v1/devices/sign-out-others',
      '/me',
      'dialog.sign-out-others',
      (core) => confirm(core, 'devices.sign-out-others', 'sign-out-others'),
    );
    refusalTest(
      'DELETE /api/v1/devices/laptop',
      '/me',
      'dialog.remove-device',
      (core) => confirm(core, 'device.laptop.remove', 'remove-device'),
    );
    refusalTest('POST /api/v1/invites', '/house', 'note.field.member.email', (core) async {
      await typeIn(core, 'member.name', 'Ada');
      await typeIn(core, 'member.email', 'ada@example.test');
      await typeIn(core, 'member.password', _password);
      await press(core, 'button.member.add');
    });
    refusalTest(
      'POST /api/v1/invites/kim/resend',
      '/house',
      'note.members.invites',
      (core) => press(core, 'button.invite.resend.kim'),
    );
    refusalTest(
      'DELETE /api/v1/invites/kim',
      '/house',
      'note.members.invites',
      (core) => press(core, 'button.invite.withdraw.kim'),
    );
    refusalTest(
      'DELETE /api/v1/members/noor',
      '/house',
      'dialog.member.remove',
      (core) => confirm(core, 'member.remove.noor', 'member.remove'),
    );
    refusalTest('PUT /api/v1/household/owner', '/house', 'dialog.member.make-owner', (core) async {
      await press(core, 'button.member.make-owner.noor');
      await typeIn(core, 'member.make-owner.password', _password);
      await press(core, 'button.member.make-owner.confirm');
    });
    refusalTest('PATCH /api/v1/agent-settings', '/house', 'note.agents', (core) => press(core, 'toggle.agents'));
  });

  for (final width in [320.0, 375.0, 1280.0]) {
    for (final language in ['en', 'fr', 'es']) {
      for (final path in _notes.keys) {
        screenTest('the notes of $path stand apart at $width in $language', size: Size(width, 6000), (core) async {
          _answer(core);
          onDemo(core, 'public');
          await openApp(core, path, me: me(language: language));
          expectWordsApart(core.tester, within: find.byType(PageScroll));
        });
      }
    }
  }
}
