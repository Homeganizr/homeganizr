import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_feature.dart';

import '../../features/demo.dart';
import '../support.dart';

final _field = Provider((ref) => ref.ifServerHas(ServerFeature.twoStep, 'new'));

void main() {
  test('each feature names a release, as the server writes it', () {
    for (final feature in ServerFeature.values) {
      expect(isVersion(feature.since), isTrue, reason: feature.name);
    }
  });

  for (final (version, has) in [
    ('0.0.9', false),
    ('v0.0.9', false),
    ('0.0.10', true),
    ('0.1.0', true),
    ('dev', true),
  ]) {
    coreTest('a field that came with 0.0.10 is ${has ? 'sent' : 'left out'} for a server of version $version', (
      core,
    ) async {
      core.server.handlers[health] = (_) => json(200, healthOf(null, version: version));
      core.show(serverHasProvider(ServerFeature.twoStep));
      await core.open();
      expect(core.container.read(serverHasProvider(ServerFeature.twoStep)), has);
      expect(core.container.read(_field), has ? 'new' : null);
    });
  }

  coreTest('a server that has not answered has everything', (core) async {
    core.server.handlers[health] = (_) => json(503, null);
    await core.open();
    expect(core.container.read(_field), 'new');
  });
}
