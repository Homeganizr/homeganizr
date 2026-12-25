import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/query/query.dart';
import 'package:homeganizr/features/things/items/items_queries.dart';

import '../../../core/support.dart';
import 'entries.dart';

const _read = 'GET /api/v1/items/drill';

void main() {
  coreTest("is read again when the household's day turns, and once more for a server that is behind", (core) async {
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(), date: 'Wed, 02 Dec 2026 22:59:00 GMT');
    core.server.handlers[_read] = (_) => json(200, detail(item('Drill')));
    await core.open(me: member());
    core.socket.hello();
    await core.wait();
    final drill = core.show(oneItemProvider('drill'));
    await core.wait();
    expect((drill.read().data?.name, core.server.count(_read)), ('Drill', 1));
    await core.wait(const Duration(seconds: 61));
    expect(core.server.count(_read), 2);
    await core.wait(Query.dayPauses.first);
    expect(core.server.count(_read), 3);
    await core.wait(const Duration(minutes: 30));
    expect(core.server.count(_read), 3);
  }, overrides: [zoneOffsetOverride(const Duration(hours: 1))]);
}
