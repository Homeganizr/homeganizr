import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/format/days.dart';
import 'package:homeganizr/core/format/fold.dart';
import 'package:homeganizr/core/format/format.dart';

import '../support.dart';

void main() {
  final en = Format('en');
  final fr = Format('fr');
  final es = Format('es');

  group('days', () {
    test('are counted as plain calendar days, across months, years and clock changes', () {
      expect(addDays('2026-12-30', 3), '2027-01-02');
      expect(addDays('2026-03-29', 1), '2026-03-30');
      expect(addDays('2026-10-25', -1), '2026-10-24');
      expect(daysBetween('2026-12-02', '2027-01-06'), 35);
    });

    test('weeks run from Monday to Sunday', () {
      expect(weekdayIndex('2026-12-07'), 0);
      expect(weekdayIndex('2026-12-13'), 6);
      expect(mondayOf('2026-12-13'), '2026-12-07');
      expect(mondayOf('2026-12-07'), '2026-12-07');
      expect(weeksAfter('2026-12-13', '2026-12-13'), 0);
      expect(weeksAfter('2026-12-13', '2026-12-14'), 1);
      expect(weeksAfter('2026-12-07', '2027-01-11'), 5);
    });
  });

  group('dates', () {
    test("the long form is the server's own", () {
      expect(en.longDay('2026-12-12'), 'Saturday 12 December 2026');
      expect(fr.longDay('2026-12-12'), 'samedi 12 décembre 2026');
      expect(fr.longDay('2026-03-01'), 'dimanche 1er mars 2026');
      expect(es.longDay('2026-12-12'), 'sábado 12 de diciembre de 2026');
      expect(es.longDay('2026-03-01'), 'domingo 1 de marzo de 2026');
    });

    test('the short form, with the year only when it is another one', () {
      expect(en.shortDay('2026-11-29'), 'Sun 29 Nov');
      expect(en.shortDay('2026-12-02', today: '2026-12-05'), 'Wed 2 Dec');
      expect(en.shortDay('2027-01-01', today: '2026-12-05'), 'Fri 1 Jan 2027');
      expect(en.shortDay('2025-12-30', today: '2026-12-05'), 'Tue 30 Dec 2025');
      expect(fr.shortDay('2026-12-02'), 'mer. 2 déc.');
      expect(fr.shortDay('2027-01-01', today: '2026-12-05'), 'ven. 1er janv. 2027');
      expect(es.shortDay('2026-12-02'), 'mié 2 dic');
      expect(es.shortDay('2027-01-01', today: '2026-12-05'), 'vie 1 ene 2027');
      expect(en.shortDayWithYear('2026-12-02'), 'Wed 2 Dec 2026');
    });

    test('the day and month', () {
      expect(en.dayMonth('2026-12-02', today: '2026-12-05'), '2 December');
      expect(fr.dayMonth('2027-01-01'), '1er janvier');
      expect(es.dayMonth('2026-12-02'), '2 de diciembre');
      expect(en.dayMonth('2027-01-01', today: '2026-12-05'), '1 January 2027');
      expect(es.dayMonth('2027-01-01', today: '2026-12-05'), '1 de enero de 2027');
      expect(en.weekdayDayMonth('2026-12-02'), 'Wednesday 2 December');
      expect(es.weekdayDayMonth('2026-12-02'), 'miércoles 2 de diciembre');
      expect(es.shortDayMonthYear('2026-12-02'), '2 de dic de 2026');
    });

    test('the smallest forms carry no stop', () {
      expect(fr.dayMonthShort('2026-12-02'), '2 déc');
      expect(en.monthShort('2026-12-02'), 'Dec');
      expect(fr.weekdayShort('2026-12-02'), 'mer');
    });

    test('a day of the month, as the language says it', () {
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 31].map(en.dayOrdinal), [
        '1st',
        '2nd',
        '3rd',
        '4th',
        '11th',
        '12th',
        '13th',
        '21st',
        '22nd',
        '23rd',
        '31st',
      ]);
      expect([1, 2, 15].map(fr.dayOrdinal), ['1er', '2', '15']);
      expect([1, 2, 15].map(es.dayOrdinal), ['1', '2', '15']);
    });

    for (final format in [en, fr, es]) {
      test('the seven short keys differ in ${format.language}', () {
        final keys = {for (var i = 0; i < 7; i++) format.weekdayKey(i)};
        expect(keys, hasLength(7));
        expect(keys.every((key) => key.length == 2), isTrue);
      });
    }
  });

  group('times', () {
    test('follow the time format', () {
      expect(['00:05', '08:00', '12:30', '20:00', '23:59'].map(en.time), [
        '12:05 AM',
        '8:00 AM',
        '12:30 PM',
        '8:00 PM',
        '11:59 PM',
      ]);
      for (final language in ['en', 'fr', 'es']) {
        final h24 = Format(language, timeFormat: TimeFormat.h24);
        expect(['00:00', '08:00', '20:00'].map(h24.time), ['00:00', '08:00', '20:00']);
      }
      final (fr12, es12) = (Format('fr', timeFormat: TimeFormat.h12), Format('es', timeFormat: TimeFormat.h12));
      expect(['08:00', '20:00'].map(fr12.time), ['8:00\u00a0AM', '8:00\u00a0PM']);
      expect(['08:00', '20:00'].map(es12.time), ['8:00\u00a0a.\u00a0m.', '8:00\u00a0p.\u00a0m.']);
    });

    test('until one is chosen, it is the one of the language', () {
      expect(fr.time('20:00'), '20:00');
      expect(es.time('20:00'), '20:00');
    });

    coreTest('and the formatters follow the member', (core) async {
      await core.open(me: member());
      final format = core.show(formatProvider);
      expect(format.read().time('20:00'), '8:00 PM');
      core.socket.say('me.updated', {'me': member(version: 2, language: 'fr', timeFormat: 'h24')});
      await core.wait();
      expect(format.read().time('20:00'), '20:00');
      expect(format.read().shortDay('2026-12-02'), 'mer. 2 déc.');
    });
  });

  test('numbers', () {
    expect(en.number(1234567.5), '1,234,567.5');
    expect(fr.number(1234567.5), '1\u202f234\u202f567,5');
    expect(es.number(1234567.5), '1.234.567,5');
    expect(es.number(1234), '1234');
    expect(es.number(1234.5), '1234,5');
  });

  test('lists', () {
    expect(en.list([]), '');
    expect(en.list(['Monday']), 'Monday');
    expect(en.list(['Monday', 'Thursday']), 'Monday and Thursday');
    expect(en.list(['Monday', 'Wednesday', 'Sunday']), 'Monday, Wednesday, and Sunday');
    expect(fr.list(['lundi', 'mardi', 'jeudi']), 'lundi, mardi et jeudi');
    expect(es.list(['lunes', 'jueves']), 'lunes y jueves');
    expect(es.list(['Ana', 'Hilario']), 'Ana e Hilario');
    expect(es.list(['agua', 'hielo']), 'agua y hielo');
  });

  test('the first letter in capital', () {
    expect(en.upperFirst('every 2 weeks'), 'Every 2 weeks');
    expect(fr.upperFirst('écartée'), 'Écartée');
    expect(en.upperFirst(''), '');
  });

  test('a search ignores capitals and accents, joined to their letter or not', () {
    expect(fold('Étagère'), 'etagere');
    expect(fold('E\u0301tage\u0300re'), 'etagere');
    expect(fold('AÑO Garçon'), 'ano garcon');
    expect(fold('shelf 2'), 'shelf 2');
  });
}
