import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/form/form_problem.dart';

enum _Field { name, notes }

void main() {
  test('one problem at a time: at its field, or by the Save key', () {
    final problem = FormProblem(_Field.values);
    addTearDown(problem.dispose);
    problem.show('Too long.', _Field.notes);
    expect((problem.at(_Field.name), problem.at(_Field.notes), problem.general), (null, 'Too long.', null));

    problem.changed(_Field.name);
    expect(problem.at(_Field.notes), 'Too long.');
    problem.changed(_Field.notes);
    expect(problem.at(_Field.notes), isNull);

    problem.show('It was not saved.');
    problem.changed(_Field.name);
    expect((problem.at(_Field.notes), problem.general), (null, 'It was not saved.'));
    problem.clear();
    expect(problem.general, isNull);
  });

  testWidgets('the field gets the focus one turn later, when the browser is done with the field that was left', (
    tester,
  ) async {
    final problem = FormProblem(_Field.values);
    await tester.pumpWidget(Focus(focusNode: problem.node(_Field.name), child: const SizedBox()));
    problem.show('Too long.', _Field.name);
    await Future<void>.value();
    await Future<void>.value();
    expect(problem.node(_Field.name).hasFocus, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(problem.node(_Field.name).hasFocus, isTrue);

    // A form that has gone meanwhile is left alone.
    problem.show('Too long.', _Field.name);
    await tester.pumpWidget(const SizedBox());
    problem.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });
}
