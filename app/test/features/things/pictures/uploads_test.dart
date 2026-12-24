import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/uploads.dart';
import 'package:homeganizr/shell/sign_out.dart';

import '../../../core/support.dart';
import 'support.dart';

void main() {
  late FakePictureDevice device;

  void uploadTest(String name, Future<void> Function(Core core, Uploads uploads) body) {
    device = FakePictureDevice();
    coreTest(name, (core) async {
      await core.open(me: member());
      core.show(signOutProvider);
      await body(core, core.container.read(uploadsProvider));
    }, overrides: [pictureDeviceProvider.overrideWith((_) => device)]);
  }

  uploadTest('leaving is asked about only while a picture is on its way', (core, uploads) async {
    device = core.container.read(pictureDeviceProvider) as FakePictureDevice;
    expect(device.asks, isFalse);
    final one = uploads.start();
    final two = uploads.start();
    one.end(saved: true);
    expect(device.asks, isTrue);
    two.end(saved: true);
    expect(device.asks, isFalse);
  });

  uploadTest('settle waits for all, also for one that starts meanwhile, and says when one was not saved', (
    core,
    uploads,
  ) async {
    final first = uploads.start();
    bool? saved;
    unawaited(uploads.settle().then((answer) => saved = answer));
    final second = uploads.start();
    first.end(saved: false);
    await core.wait();
    expect(saved, isNull);
    second.end(saved: true);
    await core.wait();
    expect(saved, isFalse);
    expect(await core.done(uploads.settle()), isTrue);
  });

  uploadTest('a session that ends elsewhere stops what is on its way, and it is said once', (core, uploads) async {
    final upload = uploads.start();
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    await core.done(core.session.refresh());
    expect(core.state, isA<SignedOut>());
    expect(upload.stopped, isTrue);
    expect(uploads.any, isFalse);
    expect(uploads.lost, isTrue);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await core.done(core.session.refresh());
    expect(uploads.lost, isFalse);
  });

  uploadTest('another member who takes over stops it too', (core, uploads) async {
    final upload = uploads.start();
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    expect(upload.stopped, isTrue);
  });

  uploadTest('after stopAll nothing starts while the sign-out is on its way', (core, uploads) async {
    final held = Held();
    core.server.handlers['DELETE /api/v1/session'] = held.call;
    final before = uploads.start();
    unawaited(core.container.read(signOutProvider.notifier).press());
    uploads.stopAll();
    expect(before.stopped, isTrue);
    final late = uploads.start();
    expect(late.stopped, isTrue);
    await core.wait();
    held.answer(noContent());
    await core.wait();
    expect(core.state, isA<SignedOut>());
    expect(uploads.lost, isTrue);
  });

  uploadTest('after a sign-out that failed, pictures are sent again', (core, uploads) async {
    core.server.handlers['DELETE /api/v1/session'] = (_) => refusal(503, 'unavailable');
    unawaited(core.container.read(signOutProvider.notifier).press());
    uploads.stopAll();
    await core.wait();
    expect(uploads.start().stopped, isFalse);
    expect(uploads.lost, isFalse);
  });
}
