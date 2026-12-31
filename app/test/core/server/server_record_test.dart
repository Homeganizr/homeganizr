import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/server_record.dart';

import 'fake_vault.dart';

const home = 'https://home.example.org';
const session = '__Host-homeganizr_session';
const devices = '__Host-homeganizr_devices';
const safe = 'Path=/; HttpOnly; Secure; SameSite=Lax';
final me = Uri.parse('$home/api/v1/me');

void main() {
  late FakeVault vault;
  late ServerRecord record;
  setUp(() {
    vault = FakeVault();
    record = ServerRecord(vault)..moveTo(home);
  });

  String? sent([Uri? address]) => record.carriedTo(address ?? me).header;

  /// The answer to a request that leaves now.
  void answer(List<String> setCookies) => record.hear(record.carriedTo(me), setCookies);

  test('the two cookies are taken from an answer, and go out with the next request', () async {
    expect(sent(), isNull);
    answer(['$session=a1; Max-Age=2592000; $safe', '$devices=x.y; Max-Age=7776000; $safe']);
    expect(sent(), '$session=a1; $devices=x.y');
    await record.written;
    expect(vault.held, {'origin': home, 'session': 'a1', 'devices': 'x.y'});
  });

  test('the cookie of the second step goes out to the server alone, and never into the vault', () async {
    const step = '__Host-homeganizr_second_step';
    answer(['$session=a1; $safe', '$devices=x; $safe']);
    answer(['$step=s1; Max-Age=300; $safe']);
    // The session and the device of before stay as they are.
    expect(sent(), '$session=a1; $devices=x; $step=s1');
    expect(sent(Uri.parse('https://other.example.org/api/v1/me')), isNull);
    answer(['$devices=y; $safe']);
    await record.written;
    expect(vault.held, {'origin': home, 'session': 'a1', 'devices': 'y'});
    expect(vault.log.join(), isNot(contains('s1')));

    // The step succeeds.
    answer(['$session=b2; $safe']);
    expect(sent(), '$session=b2; $devices=y');
    answer(['$step=s2; $safe']);
    answer(['$step=; Max-Age=0; $safe']);
    expect(sent(), '$session=b2; $devices=y');
    answer(['$step=s3; $safe']);
    final late = record.carriedTo(me);
    record.moveTo('https://other.example.org');
    record.hear(late, ['$step=s4; $safe']);
    expect(sent(Uri.parse('https://other.example.org/api/v1/me')), isNull);
  });

  test('a late first step does not come after a session that started meanwhile', () {
    final late = record.carriedTo(me);
    answer(['$session=a1; $safe']);
    record.hear(late, ['__Host-homeganizr_second_step=s1; $safe']);
    expect(sent(), '$session=a1');
  });

  for (final line in [
    'homeganizr_session=a1; $safe',
    '$session=a1; Path=/; HttpOnly',
    '$session=a1; Path=/api; Secure',
    '$session=a1; Secure',
    '$session=a1; $safe; Domain=example.org',
    'other=a1; $safe',
    '$session=a b; $safe',
    '$session="a1"; $safe',
    '$session=a1\r\nX: y; $safe',
    session,
  ]) {
    test('over https "${jsonEncode(line)}" is not taken', () {
      answer([line]);
      expect(sent(), isNull);
    });
  }

  test('over http, in development, only the plain names are taken', () {
    const local = 'http://127.0.0.1:5180';
    record.moveTo(local);
    final address = Uri.parse('$local/api/v1/me');
    record.hear(record.carriedTo(address), ['$session=a1; $safe']);
    expect(sent(address), isNull);
    record.hear(record.carriedTo(address), ['homeganizr_session=a1; Path=/', 'homeganizr_devices=x; Path=/']);
    expect(sent(address), 'homeganizr_session=a1; homeganizr_devices=x');
  });

  test('a request to any other place carries nothing, and its answer changes nothing', () {
    answer(['$session=a1; $safe']);
    for (final address in [
      'http://home.example.org/api/v1/me',
      'https://home.example.org:8443/api/v1/me',
      'https://other.example.org/api/v1/me',
      'https://example.org/api/v1/me',
      'https://home.example.org.other.example/',
      'https://sam@home.example.org/',
      'ws://home.example.org/api/v1/live',
      'ftp://home.example.org/',
      '/api/v1/me',
    ]) {
      final carried = record.carriedTo(Uri.parse(address));
      expect(carried.header, isNull, reason: address);
      record.hear(carried, ['$session=other; $safe']);
    }
    expect(sent(), '$session=a1');
    expect(sent(Uri.parse('wss://home.example.org/api/v1/live')), '$session=a1');
  });

  test('a cleared session goes, and the device stays a remembered one', () async {
    answer(['$session=a1; $safe', '$devices=x; $safe']);
    answer(['$session=; Max-Age=0; $safe']);
    expect(sent(), '$devices=x');
    await record.written;
    expect(vault.held, {'origin': home, 'devices': 'x'});
  });

  test('a late answer that clears an older session does not touch the newer one', () {
    answer(['$session=a1; $safe']);
    final late = record.carriedTo(me);
    answer(['$session=b2; $safe']);
    record.hear(late, ['$session=; Max-Age=0; $safe']);
    expect(sent(), '$session=b2');
    expect(record.hasReplaced(late), isTrue);
    expect(record.hasReplaced(record.carriedTo(me)), isFalse);
  });

  test('a late answer that renews an older session does not bring it back', () {
    answer(['$session=a1; $safe']);
    final late = record.carriedTo(me);
    answer(['$session=b2; $safe']);
    record.hear(late, ['$session=a1; Max-Age=2592000; $safe']);
    expect(sent(), '$session=b2');
  });

  test('a session that arrives after the member has left is not kept', () {
    answer(['$session=a1; $safe']);
    final late = record.carriedTo(me);
    record.endSession();
    record.hear(late, ['$session=b2; $safe']);
    expect(sent(), isNull);
  });

  test('a sign-in whose old session is cleared meanwhile is kept', () {
    answer(['$session=a1; $safe']);
    final signIn = record.carriedTo(me);
    answer(['$session=; Max-Age=0; $safe']);
    record.hear(signIn, ['$session=b2; $safe']);
    expect(sent(), '$session=b2');
  });

  test('the end of a session erases its value in the vault, and keeps the devices value', () async {
    answer(['$session=a1; $safe', '$devices=x; $safe']);
    record.endSession();
    await record.written;
    expect(vault.held, {'origin': home, 'devices': 'x'});
  });

  test('another server erases everything, before its address is stored', () async {
    answer(['$session=a1; $safe', '$devices=x; $safe']);
    final late = record.carriedTo(me);
    await record.written;
    vault.log.clear();
    var told = 0;
    record.onMoved = () => told += 1;
    record.moveTo('https://other.example');
    expect(told, 1);
    expect(sent(), isNull);
    expect(sent(Uri.parse('https://other.example/api/v1/me')), isNull);
    await record.written;
    expect(vault.log, ['erase', 'https://other.example']);
    // Back again: an answer from before the change counts no more.
    record.moveTo(home);
    record.hear(late, ['$session=b2; $safe']);
    expect(sent(), isNull);
  });

  test('the same address again keeps the session', () {
    answer(['$session=a1; $safe']);
    record.moveTo(home);
    expect(sent(), '$session=a1');
  });

  test('writes go in their order, and the last one stays', () async {
    await record.written;
    vault.log.clear();
    final slow = vault.slow = Completer<void>();
    for (final value in ['a', 'b', 'c']) {
      answer(['$session=$value; $safe']);
    }
    expect(sent(), '$session=c');
    slow.complete();
    await record.written;
    expect(vault.log, ['$home a', '$home b', '$home c']);
  });

  test('a vault that fails costs nothing but the memory after a restart', () async {
    vault.broken = true;
    answer(['$session=a1; $safe']);
    await record.written;
    expect(sent(), '$session=a1');
    vault.broken = false;
    answer(['$session=b2; $safe']);
    await record.written;
    expect(vault.held?['session'], 'b2');
  });

  test('no value is in a text', () {
    answer(['$session=secret; $safe']);
    expect('$record ${record.carriedTo(me)}', isNot(contains('secret')));
  });

  group('at the start', () {
    final stored = jsonEncode({'origin': home, 'session': 'a1', 'devices': 'x'});
    var marked = 0;
    setUp(() => marked = 0);

    Future<ServerRecord> open(FakeVault vault, {bool isInstalled = true, bool allowHttp = false}) => ServerRecord.open(
      vault,
      isInstalled: isInstalled,
      markInstalled: () async => marked += 1,
      allowHttp: allowHttp,
    );

    test('what is stored is there', () async {
      final record = await open(FakeVault(stored));
      expect(record.origin, home);
      expect(record.carriedTo(me).header, '$session=a1; $devices=x');
      expect(marked, 0);
    });

    test('the first start erases what an earlier installation left, then marks this one', () async {
      final vault = FakeVault(stored);
      final record = await open(vault, isInstalled: false);
      expect(record.origin, isNull);
      expect(vault.text, isNull);
      expect(marked, 1);
    });

    test('without the erase there is no mark, so the next start erases again', () async {
      final vault = FakeVault(stored)..broken = true;
      final record = await open(vault, isInstalled: false);
      expect(record.origin, isNull);
      expect(marked, 0);
    });

    test('a vault that cannot be read is empty', () async {
      expect((await open(FakeVault(stored)..broken = true)).origin, isNull);
    });

    for (final text in [
      '',
      '{',
      '[]',
      '{"session":"a1"}',
      '{"origin":"https://home.example.org/now","session":"a1"}',
    ]) {
      test('"$text" is empty', () async => expect((await open(FakeVault(text))).origin, isNull));
    }

    test('an address with http from a development build is not used by a release', () async {
      final text = jsonEncode({'origin': 'http://127.0.0.1:5180', 'session': 'a1'});
      expect((await open(FakeVault(text))).origin, isNull);
      expect((await open(FakeVault(text), allowHttp: true)).origin, 'http://127.0.0.1:5180');
    });
  });
}
