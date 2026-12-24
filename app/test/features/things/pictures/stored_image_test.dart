import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/session/session_epoch.dart';
import 'package:homeganizr/features/things/pictures/stored_image_other.dart';
import 'package:homeganizr/features/things/pictures/thumb.dart';

import '../../support.dart';
import 'support.dart';

const _path = '/api/v1/pictures/p1';
const _asks = 'GET $_path?size=small';

void main() {
  setUpAll(loadFonts);
  late final cache = PaintingBinding.instance.imageCache;

  void empty() => cache
    ..clear()
    ..clearLiveImages();

  SessionImage image(Core core, {String size = 'small'}) {
    final epoch = core.container.read(sessionEpochProvider);
    return SessionImage(_path, size: size, session: epoch.number, epoch: epoch, dio: core.container.read(dioProvider));
  }

  /// The engine decodes outside the test's own time.
  Future<void> load(Core core) async {
    for (var i = 0; i < 4; i++) {
      await core.wait();
      await core.tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    await core.wait();
  }

  Future<Core> open(WidgetTester tester) async {
    final core = Core(
      tester,
      overrides: [onlyScreen((_) => const Thumb(picture: Picture(id: 'p1', width: 1, height: 1)))],
    );
    addTearDown(core.container.dispose);
    addTearDown(empty);
    return core;
  }

  Future<void> close(Core core) async {
    await core.tester.pumpWidget(const SizedBox());
    await core.wait(const Duration(seconds: 1));
  }

  testWidgets('the app\'s own client fetches a stored picture from the household\'s server', (tester) async {
    final core = await open(tester);
    core.server.handlers[_asks] = pictureAnswer;
    await openApp(core, '/part', me: member());
    await load(core);
    expect(core.server.sent.map((one) => '${one.uri}').where((uri) => uri.contains(_path)), [
      '$homeOrigin$_path?size=small',
    ]);
    expect(cache.containsKey(image(core)), isTrue);
    expect(cache.containsKey(image(core, size: 'large')), isFalse);
    await close(core);
  });

  testWidgets('a picture that arrives after the end of its session is shown to nobody', (tester) async {
    final core = await open(tester);
    final held = Held();
    core.server.handlers[_asks] = held.call;
    await openApp(core, '/part', me: member());
    await load(core);
    expect(held.waiting, 1);
    final old = image(core);

    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    await load(core);
    expect(core.state.me?.member.id, 'alex');
    // The next member asks for the same picture again.
    expect(held.waiting, 2);
    expect(image(core), isNot(old));
    held.answer(pictureAnswer());
    await load(core);
    expect(cache.containsKey(old), isFalse);
    expect(cache.currentSize, 0);
    // Nobody listens to the picture of the first member any more.
    expect(tester.takeException(), anyOf(isNull, isA<StateError>()));

    held.answer(pictureAnswer());
    await load(core);
    expect(cache.containsKey(image(core)), isTrue);
    await close(core);
  });

  testWidgets('a picture whose session ends while its bytes are on their way is not even decoded', (tester) async {
    final core = await open(tester);
    final held = Held();
    core.server.handlers[_asks] = held.call;
    await openApp(core, '/part', me: member());
    await core.wait();
    final late = image(core, size: 'large');
    core.server.handlers['GET $_path?size=large'] = held.call;
    var decoded = 0;
    Object? failure;
    late
        .loadImage(late, (_, {getTargetSize}) {
          decoded += 1;
          throw UnimplementedError();
        })
        .addListener(ImageStreamListener((_, _) {}, onError: (error, _) => failure = error));
    await core.wait();
    expect(held.waiting, 2);
    core.container.read(sessionEpochProvider).next();
    held.answerAt(1, pictureAnswer());
    await load(core);
    expect(decoded, 0);
    expect(failure, isA<StateError>());
    await close(core);
  });

  testWidgets('a picture that did not load is asked for again', (tester) async {
    final core = await open(tester);
    core.server.handlers[_asks] = (_) => refusal(503, 'no');
    await openApp(core, '/part', me: member());
    await load(core);
    expect(core.server.count(_asks), 1);
    core.server.handlers[_asks] = pictureAnswer;
    expect(cache.containsKey(image(core)), isFalse);
    image(core).resolve(ImageConfiguration.empty);
    await load(core);
    expect(core.server.count(_asks), 2);
    expect(cache.containsKey(image(core)), isTrue);
    await close(core);
  });
}
