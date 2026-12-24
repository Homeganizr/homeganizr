import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/uploads.dart';

import '../../../core/support.dart';
import 'support.dart';

void main() {
  late FakePictureDevice device;

  void uploadTest(String name, Future<void> Function(Core core, Uploads uploads) body) {
    device = FakePictureDevice();
    coreTest(name, (core) async {
      await core.open(me: member());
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

  uploadTest('a session that ends elsewhere stops what is on its way, and the sign-in screen says so', (
    core,
    uploads,
  ) async {
    final upload = uploads.start();
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    await core.done(core.session.refresh());
    expect(core.state, isA<SignedOut>());
    expect(upload.stopped, isTrue);
    expect(uploads.any, isFalse);
    expect(core.container.read(notSavedProvider), {NotSaved.picture});
  });

  uploadTest('another member who takes over stops it too, and is told nothing', (core, uploads) async {
    final upload = uploads.start();
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    expect(upload.stopped, isTrue);
    expect(core.container.read(notSavedProvider), isEmpty);
  });

  uploadTest('a sign-out also waits for one that starts during the wait', (core, uploads) async {
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    final first = uploads.start();
    unawaited(core.session.signOut());
    final second = uploads.start();
    first.end(saved: true);
    await core.wait();
    expect(core.state, isA<SignedIn>());
    second.end(saved: true);
    await core.wait();
    expect(core.state, isA<SignedOut>());
    expect(core.container.read(notSavedProvider), isEmpty);
  });
}
