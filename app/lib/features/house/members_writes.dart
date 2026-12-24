import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import 'invites_query.dart';

part 'members_writes.g.dart';

@riverpod
MembersWrites membersWrites(Ref ref) => MembersWrites(ref);

/// What the household's owner does with the members and the invites. Each one reads both lists again: an invite that was
/// used meanwhile has become a member.
class MembersWrites {
  MembersWrites(this._ref);
  final Ref _ref;

  Future<Outcome<Invite>> invite({required String name, required String email, required String password}) => write(
    _ref,
    (api) => api.members.createInvite(
      body: CreateInviteRequest(name: name, email: email, password: PasswordAgain(password)),
    ),
    after: (_) => _reread(),
  );

  Future<Outcome<Invite>> sendAgain(String inviteId) =>
      write(_ref, (api) => api.members.resendInvite(inviteId: inviteId), after: (_) => _reread());

  Future<Outcome<void>> withdraw(String inviteId) =>
      writeDelete(_ref, (api) => api.members.withdrawInvite(inviteId: inviteId), after: _reread);

  Future<Outcome<void>> remove(String memberId) =>
      writeDelete(_ref, (api) => api.members.removeMember(memberId: memberId), after: _reread);

  void _reread() {
    _ref.read(householdMembersProvider.notifier).reread();
    _ref.read(waitingInvitesProvider.notifier).reread();
  }
}

/// Why a request about an invite was refused, in the app's own words where it has them.
String inviteRefusal(AppLocalizations texts, Refused<Object?> refused) => switch (refused.code) {
  // The server says which rule the name broke.
  'invalid_name' => refused.words ?? texts.membersNoteInvalidName,
  'invalid_email' => texts.membersNoteInvalidEmail,
  'already_invited' => texts.membersNoteAlreadyInvited,
  'household_full' => texts.membersNoteFull,
  'invite_not_found' => texts.membersNoteGone,
  'invite_daily_limit' => texts.membersNoteDayLimit,
  'invite_mail_paused' => texts.membersNoteMailPaused,
  // Any other 429 is a wait.
  _ => refused.status == 429 ? texts.membersNoteWait : texts.membersNoteFailed,
};
