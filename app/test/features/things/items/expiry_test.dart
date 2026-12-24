import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/format/format.dart';
import 'package:homeganizr/core/l10n/gen/app_localizations.dart';
import 'package:homeganizr/features/things/items/expiry.dart';

void main() {
  test('a day says in words whether it has passed, with the year when it is another one', () {
    String text(String language, String day) =>
        expiryText(lookupAppLocalizations(Locale(language)), Format(language), day, today: '2027-03-01');
    expect(text('en', '2027-02-28'), 'Expired Sun 28 Feb');
    expect(text('en', '2027-03-01'), 'Expires today, Mon 1 Mar');
    expect(text('en', '2027-03-02'), 'Expires Tue 2 Mar');
    expect(text('en', '2026-12-31'), 'Expired Thu 31 Dec 2026');
    expect(text('fr', '2027-03-01'), contains('lun. 1er mars'));
  });
}
