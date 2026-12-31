import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'invites_query.dart';

part 'member_writes.g.dart';

@Riverpod(keepAlive: true)
MemberWrites memberWrites(Ref ref) => MemberWrites(ref);

/// What the household's owner does with the members and the invites. Each one reads both lists again: an invite that was
/// used meanwhile has become a member.
class MemberWrites {
  MemberWrites(this._ref);
  final Ref _ref;

  Future<Outcome<Invite>> invite({required String name, required String email, required String password}) => write(
    _ref,
    (api) => api.members.createInvite(
      body: CreateInviteRequest(name: name, email: email, password: PasswordAgain(password)),
    ),
    after: (_) => _reread(),
    busyWords: true,
  );

  Future<Outcome<Invite>> sendAgain(String inviteId) =>
      write(_ref, (api) => api.members.resendInvite(inviteId: inviteId), after: (_) => _reread(), busyWords: true);

  /// Not `writeDelete`: an invite that was gone already was perhaps used, so it is not told as withdrawn.
  Future<Outcome<void>> withdraw(String inviteId) =>
      write(_ref, (api) => api.members.withdrawInvite(inviteId: inviteId), after: (_) => _reread(), busyWords: true);

  Future<Outcome<void>> remove(String memberId) =>
      writeDelete(_ref, (api) => api.members.removeMember(memberId: memberId), after: _reread, busyWords: true);

  /// Makes another member the owner. The answer is the member of this window, who no longer is.
  Future<Outcome<Me>> makeOwner(String memberId, {required String password}) => write(
    _ref,
    (api) => api.members.changeHouseholdOwner(
      body: ChangeHouseholdOwnerRequest(memberId: memberId, password: PasswordAgain(password)),
    ),
    after: (me) {
      if (me != null) _ref.read(sessionProvider.notifier).updated(me);
      _ref.read(householdMembersProvider.notifier).reread();
    },
    busyWords: true,
  );

  /// For a member who lost their authenticator app. The list is read again also after a refusal: it may be off already.
  Future<Outcome<void>> turnOffTwoStep(String memberId, {required String password}) => write(
    _ref,
    (api) => api.members.turnOffMemberTwoStep(
      memberId: memberId,
      body: TurnOffMemberTwoStepRequest(password: PasswordAgain(password)),
    ),
    after: (_) => _ref.read(householdMembersProvider.notifier).reread(),
    busyWords: true,
  );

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
  'not_in_public_demo' => refused.words ?? texts.demoRefused,
  'invite_daily_limit' => texts.membersNoteDayLimit,
  // The server is busy for a moment, in its own words.
  'unavailable' => refused.words ?? texts.membersNoteFailed,
  // Any other 429 is a wait.
  _ => refused.status == 429 ? texts.membersNoteWait : texts.membersNoteFailed,
};
