/// The member's devices as the server writes them.
library;

Map<String, Object?> device(
  String id, {
  String browser = 'firefox',
  String system = 'mac',
  bool current = false,
  bool signedIn = true,
  String lastUsed = '2020-03-05T09:00:00Z',
}) => {
  'id': id,
  'browser': browser,
  'system': system,
  'current': current,
  'signed_in': signedIn,
  'last_used_at': lastUsed,
};

final here = device('here', browser: 'chrome', system: 'windows', current: true, lastUsed: '2020-03-06T09:00:00Z');
final laptop = device('laptop');
final phoneOfSam = device('phone', browser: 'safari', system: 'ios', signedIn: false, lastUsed: '2020-02-01T09:00:00Z');
