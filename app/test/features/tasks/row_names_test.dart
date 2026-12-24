import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/tasks/row_names.dart';

NamedRow open(String task, String occurrence) => (taskId: task, occurrenceId: occurrence, pending: false);
NamedRow later(String task) => (taskId: task, occurrenceId: null, pending: false);
NamedRow waiting(String task, String occurrence) => (taskId: task, occurrenceId: occurrence, pending: true);

/// Names each list in turn, from the one before, as the screen does.
List<List<String>> draw(List<List<NamedRow>> lists) {
  var before = <String, DateNames>{};
  return [
    for (final rows in lists)
      () {
        final (:names, :after) = nameRows(before, {'d': rows});
        before = after;
        return names['d']!;
      }(),
  ];
}

void main() {
  test('a plain row that becomes the open occurrence, and turns back, keeps its name', () {
    final [a, b, c] = draw([
      [later('T')],
      [open('T', 'y')],
      [later('T')],
    ]);
    expect(b, a);
    expect(c, a);
  });

  test('an open row keeps its name while it waits and when it is undone', () {
    final [a, b, c] = draw([
      [open('T', 'x')],
      [waiting('T', 'x')],
      [open('T', 'x')],
    ]);
    expect(b, a);
    expect(c, a);
  });

  test('two rows of one task on one date never share a name, and the next one keeps its own', () {
    final [_, beside, both, after] = draw([
      [open('T', 'x')],
      [waiting('T', 'x'), open('T', 'y')],
      [waiting('T', 'x'), waiting('T', 'y')],
      [waiting('T', 'y')],
    ]);
    expect(beside.toSet(), hasLength(2));
    expect(both, beside);
    expect(after, [beside[1]]);
  });

  test('a new row never takes the name that another had just before', () {
    final [_, beside, replaced] = draw([
      [open('T', 'x')],
      [waiting('T', 'x'), open('T', 'y')],
      [open('T', 'z')],
    ]);
    expect(replaced, [beside[1]]);
    final [_, alone] = draw([
      [waiting('T', 'x')],
      [open('T', 'z')],
    ]);
    expect(alone, isNot(['T']));
  });
}
