import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/tasks/task_titles.dart';

void main() {
  test('a title matches whatever the case and the accents', () {
    expect(titleMatches('Nettoyer l\u2019\u00c9vier', ' evier '), isTrue);
    expect(titleMatches('Water the plants', 'PLANT'), isTrue);
    expect(titleMatches('Water the plants', 'bins'), isFalse);
    expect(titleMatches('Anything', '  '), isTrue);
  });

  test('A to Z follows the alphabet of the language', () {
    List<String> sorted(List<String> titles, String language) => byTitle(titles, (title) => title, language);
    expect(sorted(['Zinc', 'évier', 'Eau', 'four', 'École'], 'fr'), ['Eau', 'École', 'évier', 'four', 'Zinc']);
    expect(sorted(['Oeuvre', 'œufs', 'odeur'], 'fr'), ['odeur', 'œufs', 'Oeuvre']);
    expect(sorted(['oso', 'ñu', 'nube', 'Nz'], 'es'), ['nube', 'Nz', 'ñu', 'oso']);
    expect(sorted(['oso', 'n\u0303u', 'Nz'], 'es'), ['Nz', 'n\u0303u', 'oso']);
    expect(sorted(['Nz', 'ñu', 'nube'], 'en'), ['ñu', 'nube', 'Nz']);
    expect(sorted(['b', '2 b', '"a"', 'a b', 'ab'], 'en'), ['"a"', '2 b', 'a b', 'ab', 'b']);
  });

  test('titles that are the same keep their order', () {
    final tasks = [(1, 'Bins'), (2, 'bins'), (3, 'Attic'), (4, 'BINS')];
    expect(byTitle(tasks, (task) => task.$2, 'en').map((task) => task.$1), [3, 1, 2, 4]);
  });
}
