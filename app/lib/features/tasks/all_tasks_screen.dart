import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/places.dart';
import '../../shell/shell.dart';
import 'all_tasks_rows.dart';
import 'filter.dart';
import 'task_filters.dart';
import 'task_lists_query.dart';
import 'task_titles.dart';

/// All tasks: every running task and every paused one. The address holds what is looked for (`?q=`) and the order
/// (`?sort=az`) beside the filter, so Back, a reload and a return from the editor keep them.
class AllTasksScreen extends ConsumerStatefulWidget {
  const AllTasksScreen({super.key});

  @override
  ConsumerState<AllTasksScreen> createState() => _AllTasksScreenState();
}

class _AllTasksScreenState extends ConsumerState<AllTasksScreen> {
  final _typed = TextEditingController();
  final _find = FocusNode();
  final _add = FocusNode();
  final _retry = FocusNode();

  /// The last search that the address and the field agreed on.
  String _agreed = '';

  /// The address after the last change. The screen may not have drawn it yet.
  Uri get _address => GoRouter.of(context).state.uri;
  static String _searchIn(Uri address) => address.queryParameters['q'] ?? '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called again when the address changes.
    final here = GoRouterState.of(context).uri;
    final address = _address;
    if (address.path != here.path) return;
    final search = _searchIn(address);
    if (search == _agreed) return;
    // The address changed by itself: Back, or a link.
    _agreed = search;
    _typed.text = search;
  }

  @override
  void dispose() {
    _typed.dispose();
    _find.dispose();
    _add.dispose();
    _retry.dispose();
    super.dispose();
  }

  Uri _with(String name, String? value) {
    final address = _address;
    final query = {...address.queryParameters}..remove(name);
    return withQuery(address, {...query, name: ?value});
  }

  /// Typing and sorting leave no trail in the history.
  void _replace(Uri address) => Router.neglect(context, () => context.go('$address'));

  void _onTyped(String search) {
    if (search == _agreed) return;
    setState(() => _agreed = search);
    _replace(_with('q', search.isEmpty ? null : search));
  }

  /// Clears what is looked for and the filter, and keeps the order. A new entry in the history: Back brings them back.
  void _showAll(TaskFiltersState filters) {
    _typed.clear();
    _agreed = '';
    context.go('${const TaskFilter().on(_with('q', null))}');
    filters.cleared();
  }

  /// The "Try again" key goes when the list has been read. Its focus goes to what stays.
  void _onAnswer(Answer<TaskList>? before, Answer<TaskList> after) {
    if (before?.failure == null || after.failure != null || after.data == null || !_retry.hasFocus) return;
    // A key that goes gives its focus to the page just after the frame. This comes after that.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (mounted) (_find.context == null ? _add : _find).requestFocus();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final language = ref.watch(currentLanguageProvider);
    final answer = ref.watch(taskListsProvider);
    ref.listen(taskListsProvider, _onAnswer);
    final lists = answer.data;
    final error = errorView(answer, language);
    final problem = error == null ? null : error.words ?? texts.screensTasksLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'tasks.retry',
      label: texts.screensNowRetry,
      size: ButtonSize.sm,
      busy: answer.reading,
      focusNode: _retry,
      onPressed: () => ref.read(taskListsProvider.notifier).tryAgain(),
    );

    // The filter is there from the start: the people and the rooms are read together with the tasks.
    return TaskFilters(
      builder: (context, filters) => ShellPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShellHead(texts.screensTasksTitle, sub: texts.screensTasksSub),
            NoteRegion(
              id: 'tasks',
              child: problem == null || lists == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                      child: Note(problem, look: NoteLook.field, action: tryAgain),
                    ),
            ),
            if (lists != null)
              _lists(context, lists, filters, language.languageCode)
            else if (problem != null)
              EmptyState(problem, action: tryAgain)
            else
              LoadingLine(texts.screensTasksLoading, id: 'tasks'),
          ],
        ),
      ),
    );
  }

  Widget _lists(BuildContext context, TaskList lists, TaskFiltersState filters, String language) {
    final texts = context.l10n;
    final search = _typed.text;
    final az = _address.queryParameters['sort'] == 'az';
    var running = [
      for (final task in lists.running)
        if (titleMatches(task.title, search) && filters.matches(assignee: task.assignee?.id, room: task.room?.id)) task,
    ];
    if (az) running = byTitle(running, (task) => task.title, language);
    final paused = [
      for (final task in lists.paused)
        if (titleMatches(task.title, search) && filters.matches(assignee: task.assignee?.id, room: task.room?.id)) task,
    ];
    final none = lists.running.isEmpty && lists.paused.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterPanel(
          filters,
          label: texts.filtersLabelTasks,
          find: none
              ? null
              : Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: ArcadeTextInput(
                      id: 'tasks.find',
                      label: texts.screensTasksFindLabel,
                      pixelLabel: true,
                      prefix: ArcadeIcons.search,
                      placeholder: texts.screensTasksFindPlaceholder,
                      controller: _typed,
                      focusNode: _find,
                      autocorrect: false,
                      textInputAction: TextInputAction.unspecified,
                      onChanged: _onTyped,
                    ),
                  ),
                ),
        ),
        if (none)
          EmptyState(
            texts.screensTasksEmptyTitle,
            text: texts.screensTasksEmptyText,
            icon: ArcadeIcons.tasks,
            page: true,
            action: ArcadeButton.link(
              id: 'tasks.add',
              label: texts.shellAddTask,
              url: newTaskPath,
              variant: ButtonVariant.primary,
              size: ButtonSize.sm,
              plus: true,
              focusNode: _add,
              onPressed: () => goToNewTask(context),
            ),
          )
        else if (running.isEmpty && paused.isEmpty)
          EmptyState(
            texts.screensTasksNoMatchTitle,
            text: texts.screensTasksNoMatchText,
            icon: ArcadeIcons.tasks,
            page: true,
            action: ArcadeButton(
              id: 'tasks.show-all',
              label: texts.screensTasksShowAll,
              size: ButtonSize.sm,
              onPressed: () => _showAll(filters),
            ),
          ),
        if (running.isNotEmpty)
          RunningTasks(
            running,
            today: lists.today,
            sort: SegmentedControl(
              id: 'sort',
              legend: texts.screensTasksSortLegend,
              hideLegend: true,
              small: true,
              value: az ? 'az' : 'next',
              options: [
                SegmentedOption('next', texts.screensTasksSortNext),
                SegmentedOption('az', texts.screensTasksSortAz),
              ],
              onChanged: (sort) => _replace(_with('sort', sort == 'az' ? sort : null)),
            ),
          ),
        if (running.isNotEmpty && paused.isNotEmpty) const SizedBox(height: ArcadeSpace.s6),
        if (paused.isNotEmpty) PausedTasks(paused),
      ],
    );
  }
}
