import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' show Invite, ListedMember;
import '../../core/device/server_clock.dart';
import '../../core/household/member_color.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/query.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'add_member_form.dart';
import 'invites_query.dart';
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
  final _name = FocusNode(debugLabel: 'name of a new member');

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
    for (final node in [_place, _name, ..._nodes.values]) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(String id, _Key key) => _nodes.putIfAbsent((id, key), () => FocusNode(debugLabel: '$id ${key.name}'));

  /// The [key] of the row after [id], or else before it, among those of [now]. The name of a new member when there is
  /// none.
  FocusNode _nextTo(String id, _Key key, {required List<String> was, required List<String> now}) {
    final at = was.indexOf(id);
    for (final other in [...was.skip(at + 1), ...was.take(at).toList().reversed]) {
      final node = _node(other, key);
      if (now.contains(other) && node.context != null) return node;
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
                  for (final invite in invites.data ?? const <Invite>[]) _inviteRow(invite),
                ],
              ),
            ),
            if (owner) ...[const SizedBox(height: ArcadeSpace.s4), AddMemberForm(nameNode: _name)],
            AnnouncerRegion(_announcer, id: 'members'),
          ],
        ),
      ),
    );
  }

  // The keys send nothing yet.
  static void _notYet() {}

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
          ArcadeButton(
            id: 'member.remove.${member.id}',
            label: texts.membersRemoveKey,
            semanticLabel: texts.membersRemoveName(name: member.name),
            variant: ButtonVariant.discard,
            size: ButtonSize.sm,
            focusNode: _node(member.id, _Key.remove),
            onPressed: _notYet,
          ),
      ],
    );
  }

  Widget _inviteRow(Invite invite) {
    final texts = context.l10n;
    final failed = invite.deliveryFailed ? texts.membersDeliveryFailed : null;
    return ArcadeRow(
      key: ValueKey('invite.${invite.id}'),
      id: 'invite.${invite.id}',
      name: invite.name,
      dashed: true,
      leading: MemberMark(invite.name),
      tags: [Tag(texts.membersInvitedTag)],
      lines: [
        invite.email,
        if (invite.expiresAt.isAfter(ref.read(serverClockProvider).now()))
          texts.membersLinkGoodUntil(date: ref.watch(dayLabelProvider).long(invite.expiresAt))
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
          focusNode: _node(invite.id, _Key.resend),
          onPressed: _notYet,
        ),
        ArcadeButton(
          id: 'invite.withdraw.${invite.id}',
          label: texts.membersWithdrawKey,
          semanticLabel: texts.membersWithdrawName(name: invite.name),
          variant: ButtonVariant.discard,
          size: ButtonSize.sm,
          focusNode: _node(invite.id, _Key.withdraw),
          onPressed: _notYet,
        ),
      ],
    );
  }
}
