import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' show Invite, ListedMember;
import '../../core/device/server_clock.dart';
import '../../core/form/form_problem.dart';
import '../../core/form/shared_note.dart';
import '../../core/household/day_label.dart';
import '../../core/household/member_color.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../core/query/write.dart';
import '../../core/server/server_feature.dart';
import '../../core/server/server_health.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/demo_note.dart';
import '../../shell/list_read.dart';
import '../../shell/shell.dart';
import 'add_member_form.dart';
import 'invites_query.dart';
import 'member_writes.dart';
import 'owner_password_dialog.dart';

/// The keys of the rows. Their nodes are kept by row and key.
enum _Key { makeOwner, remove, twoStep, resend, withdraw }

/// "Members". Everyone sees who is in the household. Only its owner also sees the waiting invites, the keys on the rows
/// and the form that adds a member. For anyone else the invites are not even asked for.
class MembersPanel extends ConsumerStatefulWidget {
  const MembersPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<MembersPanel> createState() => _MembersPanelState();
}

class _MembersPanelState extends ConsumerState<MembersPanel> {
  final _place = FocusPlace.placeNode('members');
  final _form = FormProblem(AddMemberField.values);

  /// For the keys of the invites.
  final _note = SharedNote();

  /// One for each key of each row.
  final _nodes = <(String, _Key), FocusNode>{};

  /// So that "the link has run out" comes by itself.
  late final Timer _minute;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _minute.cancel();
    _form.dispose();
    _note.dispose();
    for (final node in [_place, ..._nodes.values]) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode get _name => _form.node(AddMemberField.name);

  FocusNode _node(String id, _Key key) => _nodes.putIfAbsent((id, key), () => FocusNode(debugLabel: '$id ${key.name}'));

  /// The [key] of the row after [id], or else before it, among those of [now]. The name of a new member when there is
  /// none.
  FocusNode _nextTo(String id, _Key key, {required List<String> was, required List<String> now}) {
    for (final other in neighboursOf(was, id).where(now.contains)) {
      final node = _node(other, key);
      if (node.context != null) return node;
    }
    return _name;
  }

  /// A row that has the keyboard is about to go: the keyboard goes to the same key of its neighbour.
  void _keepFocus(List<String> was, List<String> now) {
    for (final id in was) {
      if (now.contains(id)) continue;
      for (final key in _Key.values) {
        final node = _nodes[(id, key)];
        if (node == null || !node.hasPrimaryFocus) continue;
        moveKeyboard(
          _nextTo(id, key, was: was, now: now),
          scope: node,
        );
      }
    }
  }

  void _onMembers(Answer<List<ListedMember>>? before, Answer<List<ListedMember>> after) {
    final now = after.data;
    if (now == null || identical(now, before?.data)) return;
    _keepFocus(_membersOf(before?.data), _membersOf(now));
  }

  void _onInvites(Answer<List<Invite>>? before, Answer<List<Invite>> after) {
    final was = before?.data;
    final now = after.data;
    if (was == null || now == null || identical(now, was)) return;
    _keepFocus(_invitesOf(was), _invitesOf(now));
    // What had already failed when the invites were first read is only part of its row.
    final failedBefore = {
      for (final invite in was)
        if (invite.deliveryFailed) invite.id,
    };
    final said = [
      for (final invite in now)
        if (invite.deliveryFailed && !failedBefore.contains(invite.id))
          context.l10n.membersDeliveryFailedName(name: invite.name),
    ];
    if (said.isNotEmpty && ref.read(demoProvider) == null) announce(said.join(' '));
  }

  Future<void> _sendAgain(Invite invite) async {
    final note = _note.start();
    final outcome = await ref.read(memberWritesProvider).sendAgain(invite.id);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        _form.clear();
        final texts = context.l10n;
        announce(ref.read(demoProvider) == null ? texts.membersSendingAgain(name: invite.name) : texts.demoNoEmail);
      case Refused():
        note(inviteRefusal(context.l10n, outcome));
      case Dropped():
    }
  }

  /// At once, without a dialog. The keyboard goes to the next invite, if it is still in this row or nowhere.
  Future<void> _withdraw(Invite invite) async {
    final note = _note.start();
    final was = _invitesOf(ref.read(waitingInvitesProvider).data);
    final outcome = await ref.read(memberWritesProvider).withdraw(invite.id);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        _form.clear();
        announce(context.l10n.membersWithdrawn(name: invite.name));
      case Refused():
        note(inviteRefusal(context.l10n, outcome));
        if (outcome.code != 'invite_not_found') return;
      case Dropped():
        return;
    }
    // Withdrawn, or gone already. Now, while the keyboard is still on the row: when the row goes, there is nothing to move.
    if (!keyboardStillIn(_node(invite.id, _Key.withdraw)) && !_node(invite.id, _Key.resend).hasFocus) return;
    final now = _invitesOf(ref.read(waitingInvitesProvider).data);
    _nextTo(invite.id, _Key.resend, was: was, now: now).requestFocus();
  }

  /// [row] is the context of the member's row: the dialog closes by itself when the member is removed elsewhere.
  Future<void> _remove(BuildContext row, ListedMember member) async {
    final texts = context.l10n;
    final was = _membersOf(ref.read(householdMembersProvider).data);
    final removed = await confirmWrite(
      row,
      id: 'member.remove',
      barLabel: texts.membersRemoveBar,
      title: texts.membersRemoveTitle(name: member.name),
      text: texts.membersRemoveText(name: member.name),
      keepLabel: texts.membersKeepKey,
      confirmLabel: texts.membersRemoveConfirmKey,
      failedText: texts.membersNoteFailed,
      send: () => ref.read(memberWritesProvider).remove(member.id),
    );
    if (!mounted) return;
    final now = _membersOf(ref.read(householdMembersProvider).data);
    final key = _node(member.id, _Key.remove);
    if (removed) {
      _form.clear();
      announce(texts.membersRemoved(name: member.name));
      moveKeyboard(
        _nextTo(member.id, _Key.remove, was: was, now: now),
        scope: key,
      );
    } else if (!now.contains(member.id)) {
      moveKeyboard(_name, scope: key);
    }
  }

  /// [row] is the context of the key, which goes with the ownership.
  Future<void> _makeOwner(BuildContext row, ListedMember member) async {
    final texts = context.l10n;
    final done = await showOwnerPasswordDialog(
      row,
      id: 'member.make-owner',
      words: (
        bar: texts.membersMakeOwnerBar,
        title: texts.membersMakeOwnerTitle(name: member.name),
        text: texts.membersMakeOwnerText(name: member.name),
        passwordHint: texts.membersMakeOwnerPasswordHint,
        keepLabel: texts.membersMakeOwnerKeepKey,
        confirmLabel: texts.membersMakeOwnerKey,
      ),
      send: (password) => ref.read(memberWritesProvider).makeOwner(member.id, password: password),
    );
    if (!mounted || !done) return;
    announce(texts.membersMakeOwnerDone(name: member.name));
    // The keys of the owner are gone, and the form with them.
    moveKeyboard(_place, scope: _node(member.id, _Key.makeOwner));
  }

  /// [row] is the context of the key, which goes when it is done, here or elsewhere.
  Future<void> _turnOffTwoStep(BuildContext row, ListedMember member) async {
    final texts = context.l10n;
    final done = await showOwnerPasswordDialog(
      row,
      id: 'member.two-step',
      words: (
        bar: texts.membersTwoStepKey,
        title: texts.membersTwoStepTitle(name: member.name),
        text: texts.membersTwoStepText(name: member.name),
        passwordHint: texts.membersTwoStepPasswordHint,
        keepLabel: texts.membersTwoStepKeepKey,
        confirmLabel: texts.membersTwoStepKey,
      ),
      send: (password) => ref.read(memberWritesProvider).turnOffTwoStep(member.id, password: password),
    );
    if (!mounted || !done) return;
    announce(texts.membersTwoStepDone(name: member.name));
    moveKeyboard(_node(member.id, _Key.makeOwner), scope: _node(member.id, _Key.twoStep));
  }

  static List<String> _membersOf(List<ListedMember>? list) => [...?list?.map((member) => member.id)];
  static List<String> _invitesOf(List<Invite>? list) => [...?list?.map((invite) => invite.id)];

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final me = ref.watch(meProvider)?.member;
    final owner = me?.owner ?? false;
    final isPublic = ref.watch(isPublicDemoProvider);
    final canChange = owner && !isPublic;
    final canMakeOwner = canChange && ref.watch(serverHasProvider(ServerFeature.makeOwner));
    final members = ref.watch(householdMembersProvider);
    // To watch the invites is to ask for them.
    final invites = owner ? ref.watch(waitingInvitesProvider) : const Answer<List<Invite>>();
    ref.listen(householdMembersProvider, _onMembers);
    if (owner) ref.listen(waitingInvitesProvider, _onInvites);

    return Panel(
      id: 'members',
      number: widget.number,
      title: texts.membersTitle,
      child: FocusPlace(
        node: _place,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ArcadeText(texts.membersHint, style: context.type.small),
            const SizedBox(height: ArcadeSpace.s4),
            if (invites.data != null || invites.failure != null)
              ListRead(
                key: const ValueKey('invites'),
                id: 'invites',
                answer: invites,
                loading: '',
                failed: texts.membersInvitesLoadFailed,
                retry: texts.membersRetry,
                onRetry: () => ref.read(waitingInvitesProvider.notifier).tryAgain(),
                place: canChange ? _name : _place,
                framed: true,
                builder: (context, _) => const SizedBox.shrink(),
              ),
            if (invites.data == null && invites.failure != null) const SizedBox(height: 10),
            ListRead(
              key: const ValueKey('members'),
              id: 'members',
              answer: members,
              loading: texts.membersLoading,
              failed: texts.membersLoadFailed,
              retry: texts.membersRetry,
              onRetry: () => ref.read(householdMembersProvider.notifier).tryAgain(),
              place: canChange ? _name : _place,
              framed: true,
              builder: (context, list) => RowList(
                children: [
                  for (final member in list)
                    _memberRow(member, isMe: member.id == me?.id, canChange: canChange, canMakeOwner: canMakeOwner),
                  for (final invite in invites.data ?? const <Invite>[])
                    _InviteRow(
                      invite,
                      key: ValueKey('invite.${invite.id}'),
                      canChange: canChange,
                      resendNode: _node(invite.id, _Key.resend),
                      withdrawNode: _node(invite.id, _Key.withdraw),
                      onResend: () => _sendAgain(invite),
                      onWithdraw: () => _withdraw(invite),
                    ),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: _note,
              builder: (context, _) => NoteRegion(
                id: 'members.invites',
                gap: ArcadeSpace.s3,
                child: _note.words == null ? null : Note(_note.words!, look: NoteLook.field),
              ),
            ),
            if (owner) ...[
              const SizedBox(height: ArcadeSpace.s4),
              if (isPublic)
                // For the form and for the keys of all the rows.
                DemoNote('members', text: texts.demoMembers)
              else
                AddMemberForm(problem: _form, onSend: _note.start),
            ],
          ],
        ),
      ),
    );
  }

  Widget _memberRow(ListedMember member, {required bool isMe, required bool canChange, required bool canMakeOwner}) {
    final texts = context.l10n;
    final hasTwoStep = member.twoStepSignIn ?? false;
    return ArcadeRow(
      key: ValueKey('member.${member.id}'),
      id: 'member.${member.id}',
      name: member.name,
      leading: MemberMark(member.name, color: member.colour.mark),
      tags: [
        if (isMe) Tag(texts.membersYou, tint: TagTint.dim),
        if (member.owner) Tag(texts.membersOwnerTag, tint: TagTint.role),
        if (hasTwoStep) Tag(texts.twoStepTitle),
      ],
      keys: [
        if (canChange && !isMe) ...[
          if (canMakeOwner)
            Builder(
              builder: (row) => ArcadeButton(
                id: 'member.make-owner.${member.id}',
                label: texts.membersMakeOwnerKey,
                semanticLabel: texts.membersMakeOwnerName(name: member.name),
                variant: ButtonVariant.secondary,
                size: ButtonSize.sm,
                focusNode: _node(member.id, _Key.makeOwner),
                onPressed: () => unawaited(_makeOwner(row, member)),
              ),
            ),
          Builder(
            builder: (row) => ArcadeButton(
              id: 'member.remove.${member.id}',
              label: texts.membersRemoveKey,
              semanticLabel: texts.membersRemoveName(name: member.name),
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              focusNode: _node(member.id, _Key.remove),
              onPressed: () => unawaited(_remove(row, member)),
            ),
          ),
          if (hasTwoStep)
            Builder(
              builder: (row) => ArcadeButton(
                id: 'member.two-step.${member.id}',
                label: texts.membersTwoStepKey,
                semanticLabel: texts.membersTwoStepName(name: member.name),
                size: ButtonSize.sm,
                focusNode: _node(member.id, _Key.twoStep),
                onPressed: () => unawaited(_turnOffTwoStep(row, member)),
              ),
            ),
        ],
      ],
    );
  }
}

/// A waiting invite. Each of its two keys sends by itself, and is busy by itself.
class _InviteRow extends ConsumerStatefulWidget {
  const _InviteRow(
    this.invite, {
    super.key,
    required this.canChange,
    required this.resendNode,
    required this.withdrawNode,
    required this.onResend,
    required this.onWithdraw,
  });

  final Invite invite;

  /// Whether the row has its two keys.
  final bool canChange;
  final FocusNode resendNode;
  final FocusNode withdrawNode;
  final Future<void> Function() onResend;
  final Future<void> Function() onWithdraw;

  @override
  ConsumerState<_InviteRow> createState() => _InviteRowState();
}

class _InviteRowState extends ConsumerState<_InviteRow> {
  final _resending = OnceGuard();
  final _withdrawing = OnceGuard();

  @override
  void dispose() {
    _resending.dispose();
    _withdrawing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final invite = widget.invite;
    final aboutEmail = ref.watch(demoProvider) != null
        ? texts.demoNoEmail
        : invite.deliveryFailed
        ? texts.membersDeliveryFailed
        : null;
    final day = ref.watch(dayLabelProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([_resending, _withdrawing]),
      builder: (context, _) => ArcadeRow(
        id: 'invite.${invite.id}',
        name: invite.name,
        dashed: true,
        leading: MemberMark(invite.name),
        tags: [Tag(texts.membersInvitedTag)],
        lines: [
          invite.email,
          if (invite.expiresAt.isAfter(ref.read(serverClockProvider).now()))
            texts.membersLinkGoodUntil(date: day.long(invite.expiresAt))
          else
            texts.membersLinkRunOut,
          ?aboutEmail,
        ],
        keys: [
          if (widget.canChange) ...[
            ArcadeButton(
              id: 'invite.resend.${invite.id}',
              label: texts.membersResendKey,
              semanticLabel: texts.membersResendName(name: invite.name),
              semanticHint: aboutEmail,
              variant: ButtonVariant.secondary,
              size: ButtonSize.sm,
              focusNode: widget.resendNode,
              busy: _resending.busy,
              onPressed: () => unawaited(_resending.run(widget.onResend)),
            ),
            ArcadeButton(
              id: 'invite.withdraw.${invite.id}',
              label: texts.membersWithdrawKey,
              semanticLabel: texts.membersWithdrawName(name: invite.name),
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              focusNode: widget.withdrawNode,
              busy: _withdrawing.busy,
              onPressed: () => unawaited(_withdrawing.run(widget.onWithdraw)),
            ),
          ],
        ],
      ),
    );
  }
}
