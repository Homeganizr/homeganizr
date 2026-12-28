import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/server_message.dart';
import '../../../core/household/members.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../../../shell/places.dart';
import '../../../shell/shell.dart';
import '../filter.dart';
import '../now_query.dart';
import 'editor_form.dart';
import 'open_task_query.dart';
import 'task_draft.dart';
import 'task_form.dart';
import 'task_writes.dart';

/// The editor of a task: a new one, or [taskId]. Give it a key with the task's id, so that another task is another form.
///
/// The form is filled once, when everything that it offers is known. After that, what the member types is theirs, and the
/// rest follows the task: see [TaskForm].
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, this.taskId, required this.origin});

  final String? taskId;

  /// Where Back, Cancel, a save and a delete lead to.
  final EditorOrigin origin;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  TaskForm? _form;
  final _saveNote = GlobalKey();

  /// The heading keeps its focus when the pinned keys come and the frame puts its own widget around the page.
  final _page = GlobalKey();
  bool _deleting = false;

  @override
  void dispose() {
    _form?.dispose();
    super.dispose();
  }

  /// Enter, or the Save key. The guard is busy before the first check, so a second press sends nothing.
  ///
  /// The form is read here, at the press: what was typed since the last frame is not in what the screen last drew.
  void _save(TaskForm form) => unawaited(
    form.saving.run(() async {
      final taskId = widget.taskId;
      final today = ref.read(nowTasksProvider).data?.today;
      final members = ref.read(householdMembersProvider).data;
      final places = ref.read(householdPlacesProvider).data;
      final task = taskId == null ? null : ref.read(openTaskProvider(taskId)).data;
      if (today == null || members == null || places == null || (taskId != null && task == null)) return;
      // A read that has landed since the last frame counts: what the member did not change is not put back.
      if (task != null) form.follow(Draft.of(task, today), task.items);
      // A step that is written but not added yet is meant to be one.
      form.addStep();
      final draft = form.draft(members: members, places: places);
      final texts = context.l10n;
      form.problem.clear();
      if (_whatIsMissing(texts, draft, today) case (final field, final words)?) {
        return form.problem.show(words, field);
      }
      // The task got its last step elsewhere meanwhile: what is written is not dropped without a word.
      if (form.newStep.text.trim().isNotEmpty) return form.showStepProblem(texts.screensEditorStepsFull);
      if (_wrongStep(texts, draft) case (final key, final words)?) return form.showStepProblem(words, key);
      final input = draft.input(
        today,
        placesChosen: form.placesChosen,
        stepsChosen: form.stepsChosen,
        itemsChosen: form.itemsChosen,
      );
      final outcome = await ref.read(taskWritesProvider).save(taskId, input!);
      // Somebody who has left the editor is taken nowhere.
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          returnFromEditor(context, widget.origin, savedFor: data.showsOnNowFrom);
        case Refused(:final words):
          final field = _fieldOf(outcome, draft, today);
          final said = words ?? texts.screensEditorNoteFailed;
          field == EditorField.steps ? form.showStepProblem(said) : form.problem.show(said, field);
          if (field == null) _showSaveNote();
        case Dropped():
      }
    }),
  );

  /// On a phone the note can be far below the keys that were pressed.
  void _showSaveNote() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _saveNote.currentContext?.findRenderObject()?.showOnScreen());

  static (EditorField, String)? _whatIsMissing(AppLocalizations texts, Draft draft, String today) {
    if (draft.title.trim().isEmpty) return (EditorField.title, texts.screensEditorNoteTitle);
    final missing = switch (draft.problem(today)) {
      ScheduleProblem.date => (EditorField.date, texts.screensEditorNoteDate),
      ScheduleProblem.every => (EditorField.every, texts.screensEditorNoteEvery(min: '$everyMin', max: '$everyMax')),
      ScheduleProblem.firstDue => (EditorField.firstDue, texts.screensEditorNoteFirstDue),
      ScheduleProblem.lastDone => (EditorField.lastDone, texts.screensEditorNoteLastDone),
      ScheduleProblem.end => (EditorField.end, texts.screensEditorNoteEnd),
      ScheduleProblem.weekdays => (EditorField.weekdays, texts.screensEditorNoteWeekdays),
      ScheduleProblem.day => (EditorField.day, texts.screensEditorNoteDay(min: '$dayMin', max: '$dayMax')),
      ScheduleProblem.from => (EditorField.from, texts.screensEditorNoteFrom),
      null => null,
    };
    return missing ?? (draft.missesTime ? (EditorField.time, texts.screensEditorNoteTime) : null);
  }

  /// The first step that cannot be saved, and why.
  static (String, String)? _wrongStep(AppLocalizations texts, Draft draft) {
    for (final (:key, id: _, :text) in draft.steps) {
      if (text.trim().isEmpty) return (key, texts.screensEditorStepsNoteEmpty);
      if (text.trim().runes.length > taskStepLength) return (key, texts.screensEditorStepsNoteLong);
    }
    return null;
  }

  /// The field that a refusal is about. Null: it stands by the Save key.
  static EditorField? _fieldOf(Refused<Object?> refusal, Draft draft, String today) => switch (refusal.code) {
    'invalid_title' => EditorField.title,
    'invalid_notes' => EditorField.notes,
    'invalid_time_of_day' => EditorField.time,
    'member_not_found' => EditorField.person,
    'place_not_found' || 'too_many_task_places' => EditorField.places,
    'invalid_task_step' || 'too_many_task_steps' => EditorField.steps,
    'item_not_found' || 'too_many_task_items' => EditorField.items,
    'invalid_schedule' => switch (draft.refusedPart(today, refusal.field)) {
      RefusedPart.date => EditorField.date,
      RefusedPart.firstDue => EditorField.firstDue,
      RefusedPart.lastDone => EditorField.lastDone,
      RefusedPart.end => EditorField.end,
      RefusedPart.rule => EditorField.rule,
      null => null,
    },
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final EditorScreen(:taskId, :origin) = widget;
    // An address that cannot name a task is a task that is not here. Nothing is asked.
    final malformed = taskId != null && !isId(taskId);
    final now = ref.watch(nowTasksProvider);
    final members = ref.watch(householdMembersProvider);
    final places = ref.watch(householdPlacesProvider);
    final open = taskId == null || malformed
        ? null
        : ref.watch(openTaskProvider(taskId)).withChanges(ref.watch(openTaskChangesProvider));
    final task = open?.data;

    final gone =
        malformed ||
        (!_deleting &&
            switch (open?.failure) {
              ServerMessage(status: 404) => true,
              _ => false,
            });
    final today = now.data?.today;
    final everyone = members.data;
    final tree = places.data;
    final ready = !gone && today != null && everyone != null && tree != null && (taskId == null || task != null);
    if (ready) {
      _form ??= TaskForm(task == null ? Draft.blank(today) : Draft.of(task, today));
      if (task != null) _form!.follow(Draft.of(task, today), task.items);
    }
    final form = ready ? _form : null;

    return ListenableBuilder(
      listenable: Listenable.merge([form]),
      builder: (context, _) {
        final draft = form?.draft(members: everyone!, places: tree!);
        void send() => _save(form!);
        final keys = form == null
            ? null
            : FormKeys(
                main: ArcadeButton(
                  id: 'save',
                  label: taskId == null ? texts.screensEditorAddKey : texts.screensEditorSaveKey,
                  variant: ButtonVariant.primary,
                  size: ButtonSize.lg,
                  block: true,
                  busy: form.busy,
                  onPressed: send,
                ),
                others: [
                  ArcadeButton.link(
                    id: 'cancel',
                    label: texts.screensEditorCancelKey,
                    size: ButtonSize.lg,
                    block: context.isComputer,
                    url: origin.from,
                    onPressed: () => returnFromEditor(context, origin),
                  ),
                ],
              );
        final failed = [
          (now, () => ref.read(nowTasksProvider.notifier).tryAgain()),
          (members, () => ref.read(householdMembersProvider.notifier).tryAgain()),
          (places, () => ref.read(householdPlacesProvider.notifier).tryAgain()),
          if (open != null) (open, () => ref.read(openTaskProvider(taskId!).notifier).tryAgain()),
        ].where((read) => read.$1.failure != null);

        return ShellPage(
          onBack: () => returnFromEditor(context, origin),
          menuOnPhone: false,
          formKeys: keys,
          child: Column(
            key: _page,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: 18),
                  child: ArcadeButton.link(
                    id: 'back',
                    label: texts.screensEditorBack,
                    icon: ArcadeIcons.back,
                    size: ButtonSize.sm,
                    url: origin.from,
                    onPressed: () => returnFromEditor(context, origin),
                  ),
                ),
              ),
              ShellHead(
                taskId == null ? texts.screensEditorNewTitle : task?.title ?? texts.screensEditorEditTask,
                eyebrow: taskId == null ? texts.screensEditorNewTitle : texts.screensEditorEditTask,
                look: HeadingLook.h1,
                showAdd: false,
              ),
              if (gone)
                EmptyState(
                  texts.screensEditorGone,
                  page: true,
                  action: ArcadeButton.link(
                    id: 'now',
                    label: texts.screensEditorGoneAction,
                    variant: ButtonVariant.primary,
                    size: ButtonSize.sm,
                    url: _nowAddress,
                    onPressed: () => context.go(_nowAddress),
                  ),
                )
              else if (form != null)
                EditorForm(
                  form: form,
                  draft: draft!,
                  today: today!,
                  task: task,
                  members: everyone!,
                  places: tree!,
                  onSend: send,
                  onDeleting: (deleting) => mounted ? setState(() => _deleting = deleting) : null,
                  onDeleted: () => returnFromEditor(context, origin),
                  saveNote: NoteRegion(
                    key: _saveNote,
                    id: 'save',
                    gap: 26,
                    child: switch (form.problem.general) {
                      final words? => Note(words, look: NoteLook.field),
                      null => null,
                    },
                  ),
                  keys: context.isComputer ? keys : null,
                )
              else if (failed.isNotEmpty)
                EmptyState(
                  texts.screensEditorLoadFailed,
                  action: ArcadeButton(
                    id: 'editor.retry',
                    label: texts.screensEditorRetry,
                    size: ButtonSize.sm,
                    // Only what failed is read again. A read that is on its way takes no second press.
                    busy: failed.every((read) => read.$1.reading),
                    onPressed: () {
                      for (final (_, tryAgain) in failed.toList()) {
                        tryAgain();
                      }
                    },
                  ),
                )
              else
                LoadingLine(texts.screensEditorLoading, id: 'editor'),
            ],
          ),
        );
      },
    );
  }

  /// Now, with the filter that the editor was opened through.
  String get _nowAddress => ShellPlace.now.addressFrom(Uri.parse(widget.origin.from));
}
