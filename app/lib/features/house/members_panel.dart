import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' show Invite, ListedMember;
import '../../core/device/server_clock.dart';
import '../../core/form/form_problem.dart';
import '../../core/form/shared_note.dart';
import '../../core/household/member_color.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'add_member_form.dart';
import 'invites_query.dart';
import 'members_writes.dart';
import 'parts/announcer.dart';
import 'parts/day_label.dart';
import 'parts/keep_focus.dart';
import 'parts/list_read.dart';

/// The keys of the rows. Their nodes are kept by row and key.
enum _Key { remove, resend, withdraw }

/// "Members". Everyone sees who is in the household. Only its owner also sees the waiting invites, the keys on the rows
/// and the form that adds a member. For anyone else the invites are not even asked for.
class MembersPanel extends ConsumerStatefulWidget {
  const MembersPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<MembersPanel> createState() => _MembersPanelState();
}

class _MembersPanelState extends ConsumerState<MembersPanel> {
  final _announcer = Announcer();
  final _place = FocusPlace.placeNode('members');
  final _form = FormProblem(AddMemberField.values);

  /// For the keys of the invites.
  final _note = SharedNote();

  /// So that two quick presses open one dialog.
  final _removing = OnceGuard();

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
    _announcer.dispose();
    _form.dispose();
    _note.dispose();
    _removing.dispose();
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
    final at = was.indexOf(id);
    for (final other in [...was.skip(at + 1), ...was.take(at).toList().reversed]) {
      final node = _node(other, key);
      if (other != id && now.contains(other) && node.context != null) return node;
    }
    return _name;
  }

  /// A row that has the keyboard is about to go: the keyboard goes to the same key of its neighbour.
  void _keepFocus(List<String> was, List<String> now) {
    for (final id in was) {
      if (now.contains(id)) continue;
      for (final key in _Key.values) {
        if (_nodes[(id, key)]?.hasPrimaryFocus ?? false) _nextTo(id, key, was: was, now: now).requestFocus();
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
    if (said.isNotEmpty) _announcer.say(said.join(' '));
  }

  Future<void> _sendAgain(Invite invite) async {
    final note = _note.start();
    final outcome = await ref.read(membersWritesProvider).sendAgain(invite.id);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        _announcer.say(context.l10n.membersSendingAgain(name: invite.name));
      case Refused():
        note(inviteRefusal(context.l10n, outcome));
      case Dropped():
    }
  }

  /// At once, without a dialog. The keyboard goes to the next invite, if it is still in this row or nowhere.
  Future<void> _withdraw(Invite invite) async {
    final note = _note.start();
    final was = _invitesOf(ref.read(waitingInvitesProvider).data);
    final outcome = await ref.read(membersWritesProvider).withdraw(invite.id);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        _announcer.say(context.l10n.membersWithdrawn(name: invite.name));
        if (!keyboardStillIn(_node(invite.id, _Key.withdraw)) && !_node(invite.id, _Key.resend).hasFocus) return;
        final now = _invitesOf(ref.read(waitingInvitesProvider).data);
        _nextTo(invite.id, _Key.resend, was: was, now: now).requestFocus();
      case Refused():
        note(inviteRefusal(context.l10n, outcome));
      case Dropped():
    }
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
      send: () => ref.read(membersWritesProvider).remove(member.id),
    );
    if (!mounted) return;
    final now = _membersOf(ref.read(householdMembersProvider).data);
    if (removed) {
      _announcer.say(texts.membersRemoved(name: member.name));
      _nextTo(member.id, _Key.remove, was: was, now: now).requestFocus();
    } else if (!now.contains(member.id)) {
      _name.requestFocus();
    }
  }

  static List<String> _membersOf(List<ListedMember>? list) => [...?list?.map((member) => member.id)];
  static List<String> _invitesOf(List<Invite>? list) => [...?list?.map((invite) => invite.id)];

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final me = ref.watch(meProvider)?.member;
    final owner = me?.owner ?? false;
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
                place: _name,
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
              place: owner ? _name : _place,
              framed: true,
              builder: (context, list) => RowList(
                children: [
                  for (final member in list) _memberRow(member, isMe: member.id == me?.id, owner: owner),
                  for (final invite in invites.data ?? const <Invite>[])
                    _InviteRow(
                      invite,
                      key: ValueKey('invite.${invite.id}'),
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
              AddMemberForm(problem: _form, say: _announcer.say, onSend: _note.start),
            ],
            AnnouncerRegion(_announcer, id: 'members'),
          ],
        ),
      ),
    );
  }

  Widget _memberRow(ListedMember member, {required bool isMe, required bool owner}) {
    final texts = context.l10n;
    return ArcadeRow(
      key: ValueKey('member.${member.id}'),
      id: 'member.${member.id}',
      name: member.name,
      leading: MemberMark(member.name, color: member.colour.mark),
      tags: [
        if (isMe) Tag(texts.membersYou, tint: TagTint.dim),
        if (member.owner) Tag(texts.membersOwnerTag, tint: TagTint.role),
      ],
      keys: [
        if (owner && !isMe)
          Builder(
            builder: (row) => ArcadeButton(
              id: 'member.remove.${member.id}',
              label: texts.membersRemoveKey,
              semanticLabel: texts.membersRemoveName(name: member.name),
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              focusNode: _node(member.id, _Key.remove),
              onPressed: () => unawaited(_removing.run(() => _remove(row, member))),
            ),
          ),
      ],
    );
  }
}

/// A waiting invite. Each of its two keys sends by itself, and is busy by itself.
class _InviteRow extends ConsumerStatefulWidget {
  const _InviteRow(
    this.invite, {
    super.key,
    required this.resendNode,
    required this.withdrawNode,
    required this.onResend,
    required this.onWithdraw,
  });

  final Invite invite;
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
    final failed = invite.deliveryFailed ? texts.membersDeliveryFailed : null;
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
          ?failed,
        ],
        keys: [
          ArcadeButton(
            id: 'invite.resend.${invite.id}',
            label: texts.membersResendKey,
            semanticLabel: texts.membersResendName(name: invite.name),
            semanticHint: failed,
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
      ),
    );
  }
}
