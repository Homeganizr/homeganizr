import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  test('a typed time is read in both formats', () {
    const times = {
      '20:30': '20:30', '2030': '20:30', '20h30': '20:30', '20h': '20:00', '8': '08:00', '805': '08:05', //
      '8:30 PM': '20:30', '8pm': '20:00', '8:30 p. m.': '20:30', '12 AM': '00:00', '12:15 pm': '12:15',
    };
    for (final MapEntry(key: text, value: time) in times.entries) {
      expect(readTime(text), time, reason: text);
    }
    for (final text in ['', '24:00', '8:60', '20:00 PM', '0 AM', '8:3', 'soon']) {
      expect(readTime(text), isNull, reason: text);
    }
  });

  testWidgets('it is typed, stands in the format of the person, and is picked and cleared', (tester) async {
    final told = <String?>[];
    String? value = '08:00';
    await pumpDesign(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ArcadeTimeField(
          id: 'at',
          label: 'Time',
          words: frenchTime,
          clearable: true,
          value: value,
          onChanged: (time) {
            told.add(time);
            setState(() => value = time);
          },
        ),
      ),
      size: const Size(375, 700),
    );
    String shown() => tester.widget<EditableText>(find.byType(EditableText)).controller.text;
    expect(shown(), '08:00 AM');
    await tester.enterText(find.byType(TextField), '2030');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect((told.last, shown()), ('20:30', '08:30 PM'));

    Future<void> press(String id) async {
      await tester.tap(byId(id));
      await tester.pumpAndSettle();
    }

    await press('button.at.pick');
    await press('select.at.hour');
    expect(find.text('9 PM'), findsWidgets);
    await press('select.at.hour.21');
    await press('button.at.set');
    expect((told.last, shown()), ('21:30', '09:30 PM'));
    await press('button.at.pick');
    await press('button.at.clear');
    expect((told.last, shown()), (null, ''));
  });
}
