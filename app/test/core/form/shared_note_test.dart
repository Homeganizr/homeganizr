import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/form/shared_note.dart';

void main() {
  test('only the latest request sets the note, and a new one clears it', () {
    final note = SharedNote();
    final first = note.start();
    final second = note.start();
    first('The first was refused.');
    expect(note.words, isNull);
    second('The second was refused.');
    expect(note.words, 'The second was refused.');
    final third = note.start();
    expect(note.words, isNull);
    note.dispose();
    third('Too late.');
    expect(note.words, isNull);
  });
}
