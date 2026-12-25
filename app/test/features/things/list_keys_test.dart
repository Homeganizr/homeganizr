import 'package:flutter_test/flutter_test.dart';

import 'items/entries.dart' as sent;
import 'items/support.dart';

void main() {
  setUpAll(loadFonts);

  const words = {
    'en': ['Expiring soon', 'Running low'],
    'fr': ['Bientôt périmés', 'Bientôt épuisés'],
    'es': ['Caducan pronto', 'Se están agotando'],
  };

  for (final MapEntry(key: language, value: labels) in words.entries) {
    itemsTest('on a narrow phone the two keys to the lists sit evenly, in $language', size: phone, (core) async {
      core.server.handlers['GET /api/v1/expiring-items'] = (_) => json(200, sent.expiring([]));
      await openApp(core, '/things/lists', me: member(language: language));
      final expiring = core.tester.getRect(byId('link.lists.expiring'));
      final low = core.tester.getRect(byId('link.lists.low'));
      expect(expiring.top, low.top);
      expect(expiring.height, low.height);
      expect(expiring.width, moreOrLessEquals(low.width, epsilon: 1));
      // English is short enough to stay on one line. One label of two lines beside one of one line looks uneven.
      if (language == 'en') {
        for (final (tab, label) in [('expiring', labels[0]), ('low', labels[1])]) {
          final text = find.descendant(of: byId('link.lists.$tab'), matching: find.text(label));
          expect(core.tester.getSize(text).height, lessThan(25), reason: label);
        }
      }
    });
  }
}
