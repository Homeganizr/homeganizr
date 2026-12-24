import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/query/query.dart';

import '../support.dart';

// Copy this for the first test of a screen. In a feature, `@riverpod` makes the provider and the class sits in lib/.

final placesProvider = NotifierProvider<PlacesQuery, Answer<Places>>(PlacesQuery.new);

class PlacesQuery extends Notifier<Answer<Places>> with Query<Places> {
  @override
  Answer<Places> build() => query(rereadOn: {LiveEvent.places});

  @override
  Future<Places> read(HomeganizrApi api, CancelToken cancel) => api.places.listPlaces(cancelToken: cancel);
}

class PlaceNames extends ConsumerWidget {
  const PlaceNames({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(placesProvider).data;
    if (places == null) return const Text('loading', textDirection: TextDirection.ltr);
    return Text([for (final place in places.value) place.name].join(', '), textDirection: TextDirection.ltr);
  }
}

Object _place(String name) => {'id': name, 'name': name};

void main() {
  coreTest('a screen shows the answer, keeps it, and follows a live event', (core) async {
    final held = Held();
    core.server.handlers['GET /api/v1/places'] = held.call;
    await core.open(me: member());
    core.socket.hello();
    await core.wait();

    await core.tester.pumpWidget(UncontrolledProviderScope(container: core.container, child: const PlaceNames()));
    await core.wait();
    expect(find.text('loading'), findsOneWidget);

    held.answer(json(200, [_place('Kitchen')]));
    await core.wait();
    expect(find.text('Kitchen'), findsOneWidget);

    core.socket.say('places.changed');
    await core.wait();
    expect(find.text('Kitchen'), findsOneWidget);

    held.answer(json(200, [_place('Kitchen'), _place('Cellar')]));
    await core.wait();
    expect(find.text('Kitchen, Cellar'), findsOneWidget);

    await core.tester.pumpWidget(const SizedBox());
  });
}
