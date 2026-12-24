import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('a sentence is said each time that it is asked for, politely or as an alert', (tester) async {
    announce('Kitchen added.');
    announce('Kitchen added.');
    announce('No answer.', alert: true);
    await tester.pump();
    final said = tester.takeAnnouncements();
    expect(said.map((one) => one.message), ['Kitchen added.', 'Kitchen added.', 'No answer.']);
    expect(said.map((one) => one.assertiveness), [Assertiveness.polite, Assertiveness.polite, Assertiveness.assertive]);
  });

  testWidgets('what is said as a dialog closes is said once the dialog has left the page', (tester) async {
    final said = <(String, bool)>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (message) async {
      if (message case {'type': 'announce', 'data': {'message': final String text}}) {
        said.add((text, byId('dialog.delete').evaluate().isNotEmpty));
      }
      return null;
    });
    addTearDown(() => messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, null));
    await pumpDesign(
      tester,
      Builder(
        builder: (context) => ArcadeButton(
          id: 'open',
          label: 'Open',
          onPressed: () async {
            final deleted = await showConfirmation(
              context,
              id: 'delete',
              barLabel: 'Delete',
              title: 'Delete it?',
              text: 'This cannot be undone.',
              keepLabel: 'Keep it',
              confirmLabel: 'Delete it',
              onConfirm: () async => announce('Deleting.'),
              errorText: (_) => 'Not deleted.',
            );
            if (deleted) announce('Deleted.');
          },
        ),
      ),
    );
    await tester.tap(byId('button.open'));
    await tester.pumpAndSettle();
    await tester.tap(byId('button.delete.confirm'));
    await tester.pumpAndSettle();
    expect(said, [('Deleting.', false), ('Deleted.', false)]);
  });
}
