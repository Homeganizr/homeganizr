import 'package:flutter/services.dart' show TextCapitalization;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../things/item_picker/items_field.dart';
import 'done_before.dart';
import 'editor_parts.dart';
import 'form_scope.dart';
import 'life_panel.dart';
import 'place_field.dart';
import 'plain_words_box.dart';
import 'schedule_fields.dart';
import 'schedule_preview_query.dart';
import 'task_draft.dart';
import 'task_form.dart';

/// The panels of the editor and the box in plain words. The screen owns the form and the save.
class EditorForm extends ConsumerWidget {
  const EditorForm({
    super.key,
    required this.form,
    required this.draft,
    required this.today,
    required this.task,
    required this.members,
    required this.places,
    required this.onSend,
    required this.onDeleting,
    required this.onDeleted,
    required this.saveNote,
    required this.keys,
  });

  final TaskForm form;

  /// What is typed, as it would be saved.
  final Draft draft;
  final String today;

  /// The task as it was last read. Null for a new one.
  final TaskDetail? task;
  final List<ListedMember> members;
  final PlaceTree places;
  final VoidCallback onSend;
  final ValueChanged<bool> onDeleting;
  final VoidCallback onDeleted;

  /// Where a refusal that belongs to no field is said.
  final Widget saveNote;

  /// Save and Cancel under the box, on a computer.
  final Widget? keys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final task = this.task;
    final startRefusal = draft.usesLastDone ? refusalOfStart(draft, ref.watch(plainScheduleProvider(task?.id))) : null;
    // An existing task keeps the number of the policy panel free while that panel is hidden.
    final who = draft.hasDay || task != null ? 4 : 3;
    return FormScope(
      form: form,
      draft: draft,
      today: today,
      isNew: task == null,
      send: onSend,
      startRefusal: startRefusal,
      child: BesideForm(
        form: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.isComputer ? 22 : 18,
          children: [
            EnterSends(
              onEnter: onSend,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: context.isComputer ? 22 : 18,
                children: [
                  _Section('what', 1, texts.screensEditorWhatPanel, const _What()),
                  // A schedule that this build cannot show is not to be edited. The box in plain words says it all the same.
                  if (draft.kept == null) _Section('when', 2, texts.screensEditorWhenPanel, const ScheduleFields()),
                  if (draft.hasDay) _Section('policy', 3, texts.screensEditorPolicyPanel, const _Policy()),
                  _Section(
                    'who',
                    who,
                    texts.screensEditorWhoPanel,
                    _Who(members: members, places: places, items: task?.items ?? const []),
                  ),
                ],
              ),
            ),
            if (task != null) ...[
              _Section(
                'history',
                5,
                texts.screensEditorHistoryPanel,
                DoneBefore(completions: task.doneBefore, members: members),
              ),
              _Section(
                'life',
                6,
                texts.screensEditorLifePanel,
                LifePanel(task: task, onDeleting: onDeleting, onDeleted: onDeleted),
              ),
            ],
          ],
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlainWordsBox(
              taskId: task?.id,
              draft: draft,
              today: today,
              person: members.where((member) => member.id == draft.assigneeId).firstOrNull,
              place: draft.placeId.isEmpty ? null : places.find(draft.placeId),
            ),
            saveNote,
            if (keys case final keys?) ...[const SizedBox(height: 26), keys],
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.id, this.number, this.title, this.child);

  final String id;
  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => PageSection(
    id: id,
    label: title,
    child: Panel(id: id, number: number, title: title, child: child),
  );
}

class _What extends StatelessWidget {
  const _What();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    return FormStack(
      children: [
        ArcadeTextInput(
          id: 'title',
          label: texts.screensEditorTitleLabel,
          look: TextInputLook.title,
          placeholder: texts.screensEditorTitlePlaceholder,
          textCapitalization: TextCapitalization.sentences,
          controller: form.title,
          busy: form.busy,
          focusNode: scope.node(EditorField.title),
          error: scope.problem(context, EditorField.title),
          onChanged: (title) => form.change((draft) => draft.copyWith(title: title)),
          onSubmitted: (_) => scope.sendFrom(EditorField.title),
        ),
        ArcadeTextInput(
          id: 'notes',
          label: texts.screensEditorNotesLabel,
          multiline: true,
          textCapitalization: TextCapitalization.sentences,
          controller: form.notes,
          busy: form.busy,
          focusNode: scope.node(EditorField.notes),
          error: scope.problem(context, EditorField.notes),
          onChanged: (notes) => form.change((draft) => draft.copyWith(notes: notes)),
        ),
      ],
    );
  }
}

class _Policy extends StatelessWidget {
  const _Policy();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final FormScope(:form, :draft) = FormScope.of(context);
    return FormStack(
      children: [
        OptionCards(
          id: 'policy',
          legend: texts.screensEditorPolicyLegend,
          busy: form.busy,
          reselect: true,
          value: draft.missPolicy.toJson(),
          options: [
            OptionCard(
              MissPolicy.autoDiscard.toJson(),
              title: texts.screensEditorPolicyAuto,
              text: texts.screensEditorPolicyAutoText,
            ),
            OptionCard(
              MissPolicy.staysUntilHandled.toJson(),
              title: texts.screensEditorPolicyStays,
              text: texts.screensEditorPolicyStaysText,
            ),
          ],
          // A press on the chosen card is a choice too: a later change of kind then leaves it as it is.
          onChanged: (policy) =>
              form.change((draft) => draft.copyWith(missPolicy: MissPolicy.fromJson(policy), policyTouched: true)),
        ),
        if (draft.kept == null)
          ArcadeText(
            draft.kind == Kind.calendar ? texts.screensEditorPolicyHintCalendar : texts.screensEditorPolicyHintOther,
            style: context.type.small,
          ),
      ],
    );
  }
}

class _Who extends StatelessWidget {
  const _Who({required this.members, required this.places, required this.items});

  final List<ListedMember> members;
  final PlaceTree places;

  /// The items of the task as it was last read.
  final List<LocatedItem> items;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    final person = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: ArcadeText(texts.screensEditorPerson, style: context.type.fieldLabel)),
        const SizedBox(height: 6),
        FocusInside(
          node: scope.node(EditorField.person),
          child: SegmentedControl(
            id: 'person',
            legend: texts.screensEditorPerson,
            hideLegend: true,
            busy: form.busy,
            value: draft.assigneeId,
            options: [
              SegmentedOption('', texts.chipNobody),
              for (final member in members) SegmentedOption(member.id, member.name),
            ],
            onChanged: (id) => form.change((draft) => draft.copyWith(assigneeId: id)),
          ),
        ),
        FieldNote('person', scope.problem(context, EditorField.person)),
      ],
    );
    final place = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlaceField(
          places: places,
          value: draft.placeId,
          busy: form.busy,
          focusNode: scope.node(EditorField.place),
          onChanged: form.choosePlace,
        ),
        FieldNote('place', scope.problem(context, EditorField.place)),
      ],
    );
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ItemsField(
          ids: draft.itemIds,
          saved: this.items,
          known: form.knownItems,
          places: places,
          start: draft.placeId.isEmpty ? null : draft.placeId,
          today: scope.today,
          busy: form.busy,
          focusNode: scope.node(EditorField.items),
          onAdd: (item) => form.addItem(item, limit: taskItemsLimit),
          onRemove: form.removeItem,
          onGone: form.itemGone,
        ),
        FieldNote('items', scope.problem(context, EditorField.items)),
      ],
    );
    return FormStack(
      children: [
        if (context.isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 18,
            children: [
              Expanded(child: person),
              Expanded(child: place),
            ],
          )
        else ...[
          person,
          place,
        ],
        items,
      ],
    );
  }
}
