import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/query/write.dart';
import 'package:homeganizr/core/session/before_sign_out.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/things/items/items_queries.dart';
import 'package:homeganizr/features/things/pictures/item_picture.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/picture_writes.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:homeganizr/features/things/pictures/uploads.dart';
import 'package:homeganizr/shell/sign_out.dart';

import '../../support.dart';
import '../places/entries.dart' as places;
import 'support.dart';

const _put = 'PUT /api/v1/places/garage/picture';
const _delete = 'DELETE /api/v1/places/garage/picture';
const _signOut = 'DELETE /api/v1/session';
const _drillPut = 'PUT /api/v1/items/drill/picture';
const _drillDelete = 'DELETE /api/v1/items/drill/picture';

Map<String, Object?> _picture(String id) => {'id': id, 'width': 800, 'height': 600};
Map<String, Object?> _garage([String? picture]) => {
  ...places.place('Garage', 'home'),
  'picture': ?(picture == null ? null : _picture(picture)),
};
Map<String, Object?> _drill([String? picture]) => {
  'id': 'drill',
  'place_id': 'garage',
  'name': 'Drill',
  'picture': ?(picture == null ? null : _picture(picture)),
};

void main() {
  setUpAll(loadFonts);

  late FakePictureDevice device;
  late Map<String, Object?> garage;

  void pictureTest(String name, Future<void> Function(Core core, GoRouter router) body, {String? picture}) {
    testWidgets(name, (tester) async {
      tester.view
        ..physicalSize = computer
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      device = FakePictureDevice()..next = offered();
      garage = _garage(picture);
      final core = Core(tester, overrides: [pictureDeviceProvider.overrideWithValue(device)]);
      core.server.handlers.addAll({
        'GET /api/v1/places': (_) => json(200, [places.home, garage]),
        'GET /api/v1/places/garage/items': (_) => json(200, {'items': <Object>[]}),
        'GET /api/v1/places/home/items': (_) => json(200, {'items': <Object>[]}),
      });
      try {
        await body(core, await openApp(core, '/things/garage', me: member()));
        await tester.pumpWidget(const SizedBox());
        await core.wait(const Duration(seconds: 1));
      } finally {
        core.container.dispose();
      }
    });
  }

  Future<void> choose(Core core) async {
    await core.tester.ensureVisible(byId('button.picture.file'));
    await core.tester.tap(byId('button.picture.file'));
    await core.wait();
  }

  Future<void> openRemove(Core core) async {
    await core.tester.ensureVisible(byId('button.picture.remove'));
    await core.tester.tap(byId('button.picture.remove'));
    await core.wait(const Duration(milliseconds: 300));
  }

  ResponseBody saved(String id) => json(200, garage = _garage(id));
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  pictureTest('a chosen file is sent as it is, once, and shown', (core, _) async {
    final held = Held();
    core.server.handlers[_put] = held.call;
    await core.tester.ensureVisible(byId('button.picture.file'));
    await core.tester.tap(byId('button.picture.file'));
    await core.tester.tap(byId('button.picture.file'));
    await core.wait();
    await choose(core);
    expect(core.server.count(_put), 1);
    final sent = core.server.sent.last;
    expect(sent.data, png);
    expect(sent.contentType, 'application/octet-stream');
    expect(find.text('Sending the picture…'), findsOneWidget);
    expect(device.asks, isTrue);

    final said = <String>[];
    core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
      message,
    ) async {
      if (message case {'type': 'announce', 'data': {'message': final String text}}) said.add(text);
      return null;
    });
    held.answer(saved('p1'));
    await core.wait();
    expect(byId('button.picture.remove'), findsOneWidget);
    expect(find.text('Sending the picture…'), findsNothing);
    expect(said, ['Picture saved.']);
    expect(device.asks, isFalse);
    core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      null,
    );
  });

  pictureTest('a file that comes as another member takes over is not sent in their session', (core, _) async {
    core.server.handlers[_put] = (_) => saved('p1');
    final bytes = Completer<Uint8List>();
    device.next = OfferedFile(name: 'shed.png', type: 'image/png', size: png.length, read: () => bytes.future);
    await choose(core);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    // Before the next frame, as behind the camera: the page of the first member is still there.
    final sub = core.container.listen(sessionProvider, (_, _) => bytes.complete(png));
    await core.done(core.session.refresh());
    await core.wait();
    expect(core.state.me?.member.id, 'alex');
    expect(bytes.isCompleted, isTrue);
    expect(core.server.count(_put), 0);
    sub.close();
  });

  for (final (status, code) in [
    (400, 'upload_interrupted'),
    (403, 'not_in_public_demo'),
    (409, 'too_many_pictures'),
    (413, 'payload_too_large'),
    (415, 'unsupported_media_type'),
    (422, 'unreadable_picture'),
    (429, 'too_many_requests'),
  ]) {
    pictureTest('a $status $code refusal is said in the server\'s words, and the old picture stays', (core, _) async {
      core.server.handlers[_put] = (_) => refusal(status, code);
      await choose(core);
      expect(find.text('Server words.'), findsOneWidget);
      expect(byId('button.picture.remove'), findsOneWidget);
      expect(device.asks, isFalse);
    }, picture: 'p1');
  }

  pictureTest('a lost connection, and a refusal that is not about the picture, get the general line', (core, _) async {
    await choose(core);
    expect(find.text('The picture was not saved. Try again in a moment.'), findsOneWidget);
    core.server.handlers[_put] = (_) => refusal(400, 'invalid_request');
    await choose(core);
    expect(find.text('The picture was not saved. Try again in a moment.'), findsOneWidget);
    expect(find.text('Server words.'), findsNothing);
  });

  final proxyAnswers = <String, ResponseBody Function()>{
    'a page of its own': () => ResponseBody.fromString('<html>413</html>', 413),
    'an empty body': () => ResponseBody.fromString('', 413),
    'JSON without a code': () => json(413, {'message': 'Proxy words.'}),
  };
  for (final MapEntry(key: name, value: answer) in proxyAnswers.entries) {
    pictureTest('a 413 from in front of the server, with $name, does not ask to try again', (core, router) async {
      core.server.handlers[_put] = (_) => answer();
      await choose(core);
      expect(find.text('The server did not accept a picture this large.'), findsOneWidget);
      expect(find.textContaining(RegExp('Try again|Proxy')), findsNothing);
      // The same after the member left.
      final held = Held();
      core.server.handlers[_put] = held.call;
      await choose(core);
      router.go('/things');
      await core.wait();
      held.answer(answer());
      await core.wait();
      expect(
        find.text('The picture of Garage was not saved.\nThe server did not accept a picture this large.'),
        findsOneWidget,
      );
    });
  }

  pictureTest('is removed only after a confirmation, once, and the focus stays on the field', (core, _) async {
    core.server.handlers[_delete] = (_) {
      garage = _garage();
      return noContent();
    };
    await openRemove(core);
    expect(find.text('The picture of Garage is erased. You can add another one.'), findsOneWidget);
    await core.tester.tap(byId('button.picture.remove.keep'));
    await core.wait(const Duration(milliseconds: 300));
    expect(core.server.count(_delete), 0);
    await openRemove(core);
    await core.tester.tap(byId('button.picture.remove.confirm'));
    await core.tester.tap(byId('button.picture.remove.confirm'), warnIfMissed: false);
    await core.wait(const Duration(milliseconds: 300));
    expect(core.server.count(_delete), 1);
    expect(byId('dialog.picture.remove'), findsNothing);
    expect(byId('button.picture.remove'), findsNothing);
    expect(focused(), 'choose a picture');
  }, picture: 'p1');

  pictureTest('a failed removal is said in the dialog', (core, _) async {
    core.server.handlers[_delete] = (_) => refusal(500, 'internal');
    await openRemove(core);
    await core.tester.tap(byId('button.picture.remove.confirm'));
    await core.wait(const Duration(milliseconds: 300));
    expect(byId('dialog.picture.remove'), findsOneWidget);
    expect(find.textContaining('could not be removed'), findsOneWidget);
    core.server.handlers[_delete] = (_) => refusal(429, 'too_many_requests');
    await core.tester.tap(byId('button.picture.remove.confirm'));
    await core.wait(const Duration(milliseconds: 300));
    expect(find.text('Server words.'), findsOneWidget);
  }, picture: 'p1');

  Set<NotSaved> notSaved(Core core) => core.container.read(notSavedProvider);

  Future<void> signOut(Core core) async {
    core.server.handlers[_signOut] = (_) => noContent();
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    unawaited(core.session.signOut());
    await core.wait(SignOutJobs.longestWait);
    await core.wait();
    expect(core.state, isA<SignedOut>());
  }

  pictureTest('a sign-out waits for the picture, and says nothing when it is saved', (core, _) async {
    final held = Held();
    core.server.handlers[_put] = held.call;
    core.server.handlers[_signOut] = (_) => noContent();
    await choose(core);
    unawaited(core.session.signOut());
    await core.wait(SignOutJobs.longestWait - const Duration(milliseconds: 500));
    expect(core.server.count(_signOut), 0);
    held.answer(json(200, garage = _garage('p1')));
    await core.wait();
    expect(core.server.count(_signOut), 1);
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), isEmpty);
  });

  pictureTest('a picture refused inside the wait is said on the sign-in screen', (core, _) async {
    final held = Held();
    core.server.handlers[_put] = held.call;
    core.server.handlers[_signOut] = (_) => noContent();
    await choose(core);
    unawaited(core.session.signOut());
    await core.wait();
    held.answer(refusal(422, 'unreadable_picture'));
    await core.wait();
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), {NotSaved.picture});
  });

  pictureTest('one chosen while the sign-out request is on its way is not sent, and that is said', (core, _) async {
    final held = Held();
    core.server.handlers[_signOut] = held.call;
    unawaited(core.session.signOut());
    await core.wait();
    await choose(core);
    expect(core.server.count(_put), 0);
    held.answer(noContent());
    await core.wait();
    expect(notSaved(core), {NotSaved.picture});
  });

  pictureTest('a slow send is given up before the sign-out request, and the sign-in screen says so', (core, _) async {
    final held = Held();
    core.server.handlers[_put] = held.call;
    await choose(core);
    final token = core.server.sent.last.cancelToken!;
    await signOut(core);
    expect(token.isCancelled, isTrue);
    expect(core.server.count(_put), 1);
    expect(notSaved(core), {NotSaved.picture});
    expect(find.textContaining('was not saved'), findsNothing);
  });

  pictureTest('the upload itself answered "not signed in" ends the session, and counts as lost', (core, _) async {
    core.server.handlers[_put] = (_) => notSignedIn();
    await choose(core);
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), {NotSaved.picture});
  });

  pictureTest('the held picture of a new item is never sent under a session that has ended', (core, _) async {
    final writes = core.container.read(pictureWritesProvider);
    final upload = core.container.read(uploadsProvider).start();
    // The item is still being saved. The session ends, and somebody else signs in.
    await signOut(core);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    core.server.handlers[_drillPut] = (_) => json(200, _drill('p1'));
    expect(await core.done(writes.sendItemPicture('drill', PickedPicture(png), upload: upload)), isA<Dropped<Item>>());
    expect(core.server.count(_drillPut), 0);
  });

  pictureTest('one that was given up for a sign-out that failed says that it was not saved', (core, _) async {
    final held = Held();
    core.server.handlers[_put] = held.call;
    await choose(core);
    core.server.handlers[_signOut] = (_) => refusal(503, 'unavailable');
    unawaited(core.container.read(signOutProvider.notifier).press());
    await core.wait(SignOutJobs.longestWait);
    await core.wait();
    expect(core.state, isA<SignedIn>());
    expect(find.text('The picture was not saved. Try again in a moment.'), findsOneWidget);
    expect(notSaved(core), isEmpty);
    core.server.handlers[_put] = (_) => json(200, garage = _garage('p1'));
    await choose(core);
    expect(byId('button.picture.remove'), findsOneWidget);
  });

  testWidgets('the picture of a saved item is sent and removed, and its form follows', (tester) async {
    device = FakePictureDevice()..next = offered();
    var drill = _drill();
    final core = Core(
      tester,
      overrides: [
        pictureDeviceProvider.overrideWithValue(device),
        onlyScreen(
          (_) => Consumer(
            builder: (context, ref, _) => switch (ref.watch(oneItemProvider('drill')).data) {
              final item? => ItemPicture(stored: item.item, name: 'Typed', onChoose: (_) {}),
              null => const SizedBox(),
            },
          ),
        ),
      ],
    );
    addTearDown(core.container.dispose);
    core.server.handlers.addAll({
      'GET /api/v1/items/drill': (_) => json(200, {...drill, 'tasks': <Object?>[], 'more_tasks': false}),
      _drillPut: (_) => json(200, drill = _drill('p1')),
      _drillDelete: (_) {
        drill = _drill();
        return noContent();
      },
    });
    await openApp(core, '/part', me: member());
    await choose(core);
    expect(core.server.count(_drillPut), 1);
    await openRemove(core);
    expect(find.text('The picture of Drill is erased. You can add another one.'), findsOneWidget);
    // What is said, with whether the dialog was still there for a screen reader: a browser would lose it with the dialog.
    final said = <(String, bool)>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (message) async {
      if (message case {'data': {'message': final String words}}) {
        said.add((words, find.semantics.byLabel('Keep it').evaluate().isNotEmpty));
      }
      return null;
    });
    addTearDown(() => messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, null));
    await tester.tap(byId('button.picture.remove.confirm'));
    await core.wait(const Duration(milliseconds: 300));
    expect(said, [('Picture removed.', false)]);
    expect(core.server.count(_drillDelete), 1);
    expect(byId('button.picture.remove'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await core.wait(const Duration(seconds: 1));
  });

  testWidgets('a carried note is on the saved item, with the focus', (tester) async {
    final core = Core(
      tester,
      overrides: [
        pictureDeviceProvider.overrideWithValue(FakePictureDevice()),
        onlyScreen(
          (_) => ItemPicture(
            stored: const Item(id: 'drill', placeId: 'garage', name: 'Drill'),
            name: 'Drill',
            firstNote: 'Old words.',
            onChoose: (_) {},
          ),
        ),
      ],
    );
    addTearDown(core.container.dispose);
    await openApp(core, '/part', me: member());
    expect(find.text('Old words.'), findsOneWidget);
    expect(focused(), 'picture note');
    await tester.pumpWidget(const SizedBox());
    await core.wait();
  });
}
