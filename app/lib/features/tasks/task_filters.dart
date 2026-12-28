import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/members.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/query.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'filter.dart';

/// Gives a list of tasks its Who and Room filter. The address holds it, so Back, a reload and a shared link keep it.
///
/// ```dart
/// TaskFilters(
///   builder: (context, filters) => Column(children: [
///     FilterPanel(filters, label: texts.filtersLabelNow),
///     for (final task in tasks)
///       if (filters.matches(assignee: task.assignee?.id, places: task.places)) ...
///   ]),
/// )
/// ```
///
/// An address that asks for what cannot be (an unreadable value, a member who left) is replaced by what it means, once
/// the list that decides it has been read and is up to date.
class TaskFilters extends ConsumerStatefulWidget {
  const TaskFilters({super.key, required this.builder});

  final Widget Function(BuildContext context, TaskFiltersState filters) builder;

  @override
  ConsumerState<TaskFilters> createState() => TaskFiltersState();
}

class TaskFiltersState extends ConsumerState<TaskFilters> {
  final _who = ChoiceKeys();
  bool _cleaning = false;

  /// What the list shows now.
  TaskFilter get filter => _filter;
  TaskFilter _filter = const TaskFilter();

  /// The other members, the oldest first. Null until they are read.
  List<ListedMember>? get others => _others;
  List<ListedMember>? _others;

  /// Null until they are read.
  List<Place>? get rooms => _rooms;
  List<Place>? _rooms;

  /// Whether a task with this assignee at these places is in the list.
  bool matches({required String? assignee, required List<TaskPlace> places}) => _filter.matches(
    assignee: assignee,
    rooms: places.map((place) => place.roomId),
    own: ref.read(meProvider)?.member.id,
  );

  /// A choice of the member: a new entry in the history, so that Back undoes it.
  void choose({String? who, String? room}) => _go(_asked().copyWith(who: who, room: room));

  /// The "Show everything" key: everyone and any room again.
  void reset() {
    if (_go(const TaskFilter())) cleared();
  }

  /// For a screen that cleared the filter in the address itself. The key that was pressed is gone, so the focus goes to
  /// "Everyone", and a screen reader hears what happened.
  void cleared() {
    final everyone = _who.nodeOf(TaskFilter.all)..requestFocus();
    everyone.context?.findRenderObject()?.showOnScreen();
    announce(context.l10n.filtersCleared);
  }

  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }

  /// The address after the last press. The screen may not have drawn it yet.
  Uri get _address => GoRouter.of(context).state.uri;

  bool _go(TaskFilter next) {
    final address = _address;
    if (next.isOn(address)) return false;
    context.go('${next.on(address)}');
    return true;
  }

  TaskFilter _asked() => _read(_address, ref.read(householdMembersProvider), ref.read(householdPlacesProvider));

  TaskFilter _read(Uri address, Answer<List<ListedMember>> members, Answer<PlaceTree> places) => TaskFilter.from(
    address.queryParameters,
    own: ref.read(meProvider)?.member.id,
    members: _isCurrent(members) ? members.data!.map((member) => member.id) : null,
    rooms: _isCurrent(places) ? places.data!.rooms.map((room) => room.id) : null,
  );

  /// A list that is being read again, or whose last read failed, may be older than the address.
  static bool _isCurrent(Answer<Object> answer) => answer.data != null && answer.failure == null && !answer.reading;

  void _clean() {
    if (_cleaning) return;
    _cleaning = true;
    // A list that is shown again starts its new read just after the frame. It decides nothing before that.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        _cleaning = false;
        if (!mounted) return;
        final address = _address;
        if (address.path != GoRouterState.of(context).uri.path) return;
        final means = _asked();
        if (!means.isOn(address)) Router.neglect(context, () => context.go('${means.on(address)}'));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final own = ref.watch(meProvider.select((me) => me?.member.id));
    final members = ref.watch(householdMembersProvider);
    final places = ref.watch(householdPlacesProvider);
    final address = GoRouterState.of(context).uri;
    _filter = _read(address, members, places);
    _others = members.data?.where((member) => member.id != own).toList();
    _rooms = places.data?.rooms;
    if (!_filter.isOn(address)) _clean();
    return widget.builder(context, this);
  }
}

/// The Who and Room keys. Nothing on them counts anything: a filter is a way to look.
class FilterPanel extends StatelessWidget {
  const FilterPanel(this.filters, {super.key, required this.label, this.find, this.stacked = false});

  final TaskFiltersState filters;

  /// Names it for a screen reader.
  final String label;

  /// A field above the keys.
  final Widget? find;

  /// One column on the computer too, for a narrow side of the page.
  final bool stacked;

  /// A longer name would make a key wider than a phone.
  static const double _longestName = 192;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    final computer = context.isComputer;
    final rooms = filters.rooms ?? const [];

    final who = _keys(
      id: 'who',
      legend: texts.filtersWho,
      value: filters.filter.who,
      focus: filters._who,
      onChanged: (who) => filters.choose(who: who),
      options: [
        SegmentedOption(TaskFilter.all, texts.filtersEveryone),
        SegmentedOption(TaskFilter.me, texts.filtersMine),
        for (final member in filters.others ?? const <ListedMember>[])
          SegmentedOption(member.id, member.name, maxWidth: _longestName),
        SegmentedOption(TaskFilter.nobody, texts.filtersNobodys),
      ],
    );
    final room = rooms.isEmpty
        ? null
        : _keys(
            id: 'room',
            legend: texts.filtersRoom,
            value: filters.filter.room,
            onChanged: (room) => filters.choose(room: room),
            options: [
              SegmentedOption(TaskFilter.all, texts.filtersAnyRoom),
              for (final room in rooms) SegmentedOption(room.id, room.name, maxWidth: _longestName),
            ],
          );

    final column = !computer || stacked;
    final parts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        ?find,
        if (column) ...[
          who,
          ?room,
        ] else
          LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 40,
              children: [
                // Who takes what its keys need, up to half. Room scrolls in the rest.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                  child: who,
                ),
                Expanded(child: room ?? const SizedBox.shrink()),
              ],
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'filters',
      role: SemanticsRole.form,
      label: label,
      child: Padding(
        padding: EdgeInsets.only(bottom: computer && stacked ? 0 : ArcadeSpace.s6),
        child: computer
            ? Face(
                look: FaceLook(face: colors.surfaceCard, edge: colors.borderLine, radius: ArcadeRadius.md),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: parts,
              )
            : parts,
      ),
    );
  }

  Widget _keys({
    required String id,
    required String legend,
    required String value,
    required ValueChanged<String> onChanged,
    required List<SegmentedOption> options,
    ChoiceKeys? focus,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // The group itself says it.
      ExcludeSemantics(child: SmallLabel(legend)),
      SegmentedControl(
        id: id,
        legend: legend,
        hideLegend: true,
        small: true,
        scroll: true,
        keys: focus,
        value: value,
        onChanged: onChanged,
        options: options,
      ),
    ],
  );
}

/// In place of a list that is empty because of the filter: what it says, and the key that shows everything again.
class EmptyByFilter extends StatelessWidget {
  const EmptyByFilter(this.filters, {super.key, required this.title, required this.text, this.icon, this.page = false});

  final TaskFiltersState filters;
  final String title;
  final String text;
  final ArcadeIcons? icon;

  /// The look for a whole page.
  final bool page;

  @override
  Widget build(BuildContext context) => EmptyState(
    title,
    text: text,
    icon: icon,
    page: page,
    action: ArcadeButton(
      id: 'filters.show-everything',
      label: context.l10n.filtersShowEverything,
      size: ButtonSize.sm,
      onPressed: filters.reset,
    ),
  );
}
