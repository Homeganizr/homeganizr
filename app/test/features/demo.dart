import 'package:homeganizr/core/api/gen/homeganizr_api.dart';

import 'support.dart';

const health = 'GET /api/v1/health';
const demoEmail = 'visitor@example.test';
const demoPassword = 'come on in';

/// 3:00 on the device's clock, on a day in the year of no other test.
final resetsAt = DateTime(2099, 12, 31, 3);

/// The health of a server as it writes it, a demo when [kind] is `store` or `public`.
Map<String, Object?> healthOf(String? kind, {DateTime? resets, String version = 'dev'}) => Health.fromJson({
  'status': 'ok',
  'version': version,
  'minimum_app_version': '0.0.1',
  if (kind != null)
    'demo': {
      'kind': kind,
      'resets_at': (resets ?? resetsAt).toUtc().toIso8601String(),
      if (kind == 'public') 'sign_in': {'email': demoEmail, 'password': demoPassword},
    },
}).toJson();

/// The server of the test is a demo of this [kind]. Call it before `openApp`.
void onDemo(Core core, String? kind, {DateTime? resets}) =>
    core.server.handlers[health] = (_) => json(200, healthOf(kind, resets: resets));
