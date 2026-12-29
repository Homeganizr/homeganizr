import 'package:flutter/widgets.dart';

import '../core/l10n/l10n.dart';
import '../design/design.dart';
import 'way_back.dart';

const newTaskPath = '/tasks/new';

/// The member's own screen. It is no entry of the menu: the key with their initial opens it.
const mePath = '/me';

/// Every "Add task" key goes through here.
void goToNewTask(BuildContext context) => openEditor(context, newTaskPath);

/// The entries of the menu, in their order.
enum ShellPlace {
  now('/now', ArcadeIcons.now, carriesFilter: true),
  upcoming('/upcoming', ArcadeIcons.upcoming, carriesFilter: true),
  tasks('/tasks', ArcadeIcons.tasks, carriesFilter: true, alone: true),
  things('/things', ArcadeIcons.things),
  house('/house', ArcadeIcons.house);

  const ShellPlace(this.path, this.icon, {this.carriesFilter = false, this.alone = false});

  final String path;
  final ArcadeIcons icon;

  /// Who and Room follow the member between the three lists of tasks.
  final bool carriesFilter;

  /// Only its own address is this place, not the ones under it: a task is not "All tasks".
  final bool alone;

  String label(AppLocalizations texts) => switch (this) {
    now => texts.shellNavNow,
    upcoming => texts.shellNavUpcoming,
    tasks => texts.shellNavTasks,
    things => texts.shellNavThings,
    house => texts.shellNavHouse,
  };

  /// Whether the screen at [here] is this place.
  bool holds(Uri here) => here.path == path || (!alone && here.path.startsWith('$path/'));

  /// The address that its key leads to from [here].
  String addressFrom(Uri here) {
    if (!carriesFilter || !values.any((place) => place.carriesFilter && place.path == here.path)) return path;
    final carried = {
      for (final name in const ['who', 'room'])
        if (here.queryParameters[name] case final value? when value.isNotEmpty) name: value,
    };
    return Uri(path: path, queryParameters: carried.isEmpty ? null : carried).toString();
  }
}
