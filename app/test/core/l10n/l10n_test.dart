import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/gen/app_localizations.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/core/l10n/rich_text.dart';

void main() {
  AppLocalizations of(String code) => lookupAppLocalizations(Locale(code));

  test('the generated languages are the supported ones', () {
    expect(AppLocalizations.supportedLocales, supportedLanguages);
  });

  test('each language has its text and its plural rule', () {
    expect(of('en').screensNowTitle, isNot(of('fr').screensNowTitle));
    // Zero is plural in English and Spanish, and singular in French.
    expect(of('en').findCount(count: 0), of('en').findCount(count: 2).replaceFirst('2', '0'));
    expect(of('fr').findCount(count: 0), of('fr').findCount(count: 1).replaceFirst('1', '0'));
    expect(of('fr').findCount(count: 2), isNot(of('fr').findCount(count: 1).replaceFirst('1', '2')));
  });

  test('tags become spans, and a name that looks like a tag stays a name', () {
    final spans = richText(of('en').screensHouseSignedIn(name: '<b>Ada</b>'), {
      'b': (children) => TextSpan(
        style: const TextStyle(fontWeight: FontWeight.w700),
        children: children,
      ),
    });
    expect(spans, hasLength(2));
    expect(TextSpan(children: spans).toPlainText(), 'Signed in as <b>Ada</b>');
    expect(spans.last.style!.fontWeight, FontWeight.w700);
  });
}
