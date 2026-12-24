import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/auth/links/email_links.dart';

void main() {
  test('a token is read only when there is exactly one, within 256 characters', () {
    expect(readToken('#token=abc'), 'abc');
    expect(readToken('#token=a%2Bb'), 'a+b');
    expect(readToken('#token=abc&token=def'), isNull);
    expect(readToken('#other=abc'), isNull);
    expect(readToken('#token='), isNull);
    expect(readToken('#'), isNull);
    expect(readToken('#token=%E0%A4%A'), isNull);
    expect(readToken('#token=${'a' * 256}'), isNotNull);
    expect(readToken('#token=${'a' * 257}'), isNull);
  });

  test('each link has an entry of its own, and an earlier one is found again', () {
    final links = EmailLinks();
    var told = 0;
    links.addListener(() => told++);
    final first = links.open(joinPath, '#token=first');
    final second = links.open(joinPath, '#token=second');
    expect(first, isNot(second));
    expect(links.entryAt(joinPath), second);
    links.show(joinPath, first);
    expect(told, 3);
    expect(links.tokenOf(links.entryAt(joinPath)!), 'first');
    expect(links.entryAt(confirmPath), isNull);
  });

  test('a used link is gone, and the text of the object never holds a token', () {
    final links = EmailLinks();
    final entry = links.open(joinPath, '#token=secret-one');
    expect('$links $entry', isNot(contains('secret-one')));
    links.forget(entry);
    expect((links.tokenOf(entry), links.stateOf(entry)), (null, LinkState.absent));
    final refused = links.open(confirmPath, '#token=secret-two')..toString();
    links.refuse(refused);
    expect((links.tokenOf(refused), links.stateOf(refused)), (null, LinkState.refused));
  });

  test('an entry that this page does not know, as after a reload, has no link', () {
    final links = EmailLinks()..show(joinPath, '1-2-3-4');
    expect(links.stateOf(links.entryAt(joinPath)), LinkState.absent);
  });
}
