import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/query/write.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/camera_problem.dart';
import 'package:homeganizr/features/things/pictures/item_picture.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/picture_field.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:homeganizr/features/things/pictures/thumb.dart';
import 'package:homeganizr/features/things/pictures/unsent.dart';

import '../../support.dart';
import 'support.dart';

const _stored = Picture(id: 'p1', width: 800, height: 600);

void main() {
  setUpAll(loadFonts);

  /// One field, with what it hands on in [chosen].
  Future<FakePictureDevice> openField(
    WidgetTester tester, {
    bool touch = false,
    bool shown = false,
    List<PickedPicture>? chosen,
  }) async {
    final device = FakePictureDevice(hasCamera: touch);
    final core = Core(
      tester,
      overrides: [
        pictureDeviceProvider.overrideWithValue(device),
        onlyScreen(
          (_) => Consumer(
            builder: (_, ref, _) => PictureField(
              name: 'Garage',
              image: shown ? storedPicture(ref, _stored, large: true) : null,
              onChosen: (picture) => chosen?.add(picture),
              onRemove: () {},
            ),
          ),
        ),
      ],
    );
    addTearDown(core.container.dispose);
    await openApp(core, '/part', me: member());
    return device;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a computer has one key, and a chosen file is read and handed on', (tester) async {
    final chosen = <PickedPicture>[];
    final device = await openField(tester, chosen: chosen);
    expect(find.text('Take a photo or choose a file.'), findsOneWidget);
    expect(byId('button.picture.camera'), findsNothing);
    device.next = offered();
    await tester.tap(byId('button.picture.file'));
    await tester.pump();
    await tester.pump();
    expect(chosen.single.bytes, png);
    await close(tester);
  });

  testWidgets('on a touch screen the camera and the files have a key each, which say that they replace', (
    tester,
  ) async {
    final device = await openField(tester, touch: true, shown: true);
    await tester.tap(byId('button.picture.camera'));
    await tester.pump();
    await tester.tap(byId('button.picture.file'));
    await tester.pump();
    expect(device.opened, ['camera', 'file']);
    expect(find.bySemanticsLabel('Take a photo to replace the picture'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose a file to replace the picture'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a file of another kind or over 10 MB is refused without being read', (tester) async {
    final chosen = <PickedPicture>[];
    final reads = <String>[];
    final device = await openField(tester, chosen: chosen);
    Future<void> choose(OfferedFile file) async {
      device.next = file;
      await tester.tap(byId('button.picture.file'));
      await tester.pump();
      await tester.pump();
    }

    await choose(offered(name: 'a.gif', type: 'image/gif', reads: reads));
    expect(find.text('A picture has to be a JPEG, PNG or WebP file.'), findsOneWidget);
    await choose(offered(size: 10000001, reads: reads));
    expect(find.textContaining('larger than 10 MB'), findsOneWidget);
    expect(reads, isEmpty);
    // The device does not always know the type.
    await choose(offered(name: 'a.JPG', type: '', size: 10000000, reads: reads));
    expect(reads, ['a.JPG']);
    expect(find.textContaining('larger than 10 MB'), findsNothing);
    expect(chosen, hasLength(1));
    await close(tester);
  });

  testWidgets('a camera that is refused or missing is said, with where to allow it', (tester) async {
    final device = await openField(tester, touch: true);
    for (final (problem, words) in [
      (CameraProblem.refused, 'The camera is not allowed. Allow it for Homeganizr in the settings of this device.'),
      (CameraProblem.none, 'No camera was found on this device.'),
      (StateError('no'), 'The picture was not saved. Try again in a moment.'),
    ]) {
      device.problem = problem;
      await tester.tap(byId('button.picture.camera'));
      await tester.pump();
      await tester.pump();
      expect(find.text(words), findsOneWidget);
    }
    await close(tester);
  });

  testWidgets('a picture that does not load has a line in its place, and keeps its keys', (tester) async {
    await openField(tester, shown: true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('The picture did not load.'), findsOneWidget);
    expect(byId('image.picture'), findsNothing);
    expect(byId('button.picture.file'), findsOneWidget);
    expect(byId('button.picture.remove'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a new item holds its picture, and it is taken back without a question', (tester) async {
    final device = FakePictureDevice()..next = offered();
    PickedPicture? held;
    var locked = false;
    late StateSetter change;
    final core = Core(
      tester,
      overrides: [
        pictureDeviceProvider.overrideWithValue(device),
        onlyScreen(
          (_) => StatefulBuilder(
            builder: (context, setState) {
              change = setState;
              return ItemPicture(
                name: ' Saw ',
                chosen: held,
                locked: locked,
                onChoose: (picture) => setState(() => held = picture),
              );
            },
          ),
        ),
      ],
    );
    addTearDown(core.container.dispose);
    await openApp(core, '/part', me: member());
    await tester.tap(byId('button.picture.file'));
    await core.wait();
    expect(held, isNotNull);
    expect(find.bySemanticsLabel('Picture of Saw'), findsOneWidget);
    expect(find.text('The picture will be sent when you save.'), findsOneWidget);

    change(() => locked = true);
    await tester.pump();
    await tester.tap(byId('button.picture.remove'));
    await tester.tap(byId('button.picture.file'));
    await core.wait();
    expect(held, isNotNull);
    expect(device.opened, ['file']);

    change(() => locked = false);
    await tester.pump();
    while (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<ArcadeButton>()?.id !=
        'picture.remove') {
      await tab(tester);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(held, isNull);
    expect(byId('button.picture.remove'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'choose a picture');
    await close(tester);
  });

  testWidgets('small pictures load when they come near the screen, and none is left after the session', (tester) async {
    final cache = PaintingBinding.instance.imageCache;
    final core = Core(
      tester,
      overrides: [
        onlyScreen(
          (_) => const Column(
            children: [
              Thumb(picture: _stored),
              Thumb(),
              SizedBox(height: 5000),
              Thumb(picture: Picture(id: 'far', width: 1, height: 1)),
            ],
          ),
        ),
      ],
    );
    addTearDown(core.container.dispose);
    const small = 'GET /api/v1/pictures/p1?size=small';
    const far = 'GET /api/v1/pictures/far?size=small';
    core.server.handlers[small] = pictureAnswer;
    core.server.handlers[far] = pictureAnswer;
    await openApp(core, '/part', me: member());
    Future<void> load() async {
      for (var i = 0; i < 4; i++) {
        await core.wait();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      await core.wait();
    }

    await load();
    expect(core.server.count(small), 1);
    expect(core.server.count(far), 0);
    expect(cache.currentSize, 1);
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(4800);
    await tester.pump();
    await load();
    expect(core.server.count(far), 1);

    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    // Nothing may be built between: the cache is empty as soon as the session has changed.
    int? left;
    final sub = core.container.listen(sessionProvider, (_, session) {
      left ??= cache.currentSize + cache.liveImageCount + cache.pendingImageCount;
    });
    await core.done(core.session.refresh());
    expect(core.state.me?.member.id, 'alex');
    expect(left, 0);
    sub.close();
    await close(tester);
    cache
      ..clear()
      ..clearLiveImages();
  });

  screenTest('a picture that failed after the member left is said on any screen, until it is dismissed', (core) async {
    await openApp(core, '/things', me: member());
    final report = core.container.read(unsentProvider.notifier).reporter();
    report(const UnsentPicture(PictureChange.send, name: 'Garage', refused: Refused<Object?>()));
    await core.wait();
    expect(find.text('The picture of Garage was not saved.\nTry again in a moment.'), findsOneWidget);
    await core.tester.tap(byId('button.picture.dismiss'));
    await core.wait();
    expect(find.textContaining('was not saved'), findsNothing);
    // The next member is told nothing.
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    report(const UnsentPicture(PictureChange.send, name: 'Garage', refused: Refused<Object?>()));
    await core.wait();
    expect(find.textContaining('was not saved'), findsNothing);
  });
}
