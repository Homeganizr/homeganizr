import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device/server_clock.dart';
import '../core/format/format.dart';
import '../core/household/day_label.dart';
import '../core/l10n/l10n.dart';
import '../core/server/server_health.dart';
import '../design/design.dart';

/// Stands in the place of a form or a key that a public demo refuses, and says why. Show it while `isPublicDemoProvider`
/// is true, so that nobody fills in a form for nothing.
class DemoNote extends StatelessWidget {
  const DemoNote(this.what, {super.key, this.text});

  /// What is refused. Its name for tests is `note.demo.<what>`.
  final String what;

  /// Null: that it is switched off in the demo, and why.
  final String? text;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    identifier: 'note.demo.$what',
    child: Note(text ?? context.l10n.demoRefused, look: NoteLook.field),
  );
}

/// The quiet line on every screen of a demo: what this server is, and when everything goes back to how it began, by the
/// clock of the person's device. On any other server it is not there and takes no room.
///
/// It is no `NoteRegion`: it stays, so a screen reader reads it in its place and is not interrupted on each screen.
class DemoBanner extends ConsumerWidget {
  const DemoBanner({super.key, this.below = ArcadeSpace.s4});

  /// The room under the line.
  final double below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(demoProvider);
    if (demo == null) return const SizedBox.shrink();
    final format = ref.watch(formatProvider);
    final today = dayOnDevice(ref.watch(serverClockProvider).now());
    return Padding(
      padding: EdgeInsets.only(bottom: below),
      child: Semantics(
        container: true,
        identifier: 'note.demo',
        child: Note(
          context.l10n.demoBanner(
            day: format.weekdayDayMonth(dayOnDevice(demo.resetsAt), today: today),
            time: DayLabel.together(format.time(timeOnDevice(demo.resetsAt))),
          ),
          look: NoteLook.line,
        ),
      ),
    );
  }
}
