import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/members.dart';
import '../../core/query/write.dart';
import 'two_step_query.dart';

part 'two_step_writes.g.dart';

@Riverpod(keepAlive: true)
TwoStepWrites twoStepWrites(Ref ref) => TwoStepWrites(ref);

/// The member's own two-step sign-in. The key and the recovery codes are in the outcome alone: the panel keeps them while
/// it shows them. After a refusal the state is read again, because it may have changed elsewhere.
class TwoStepWrites {
  TwoStepWrites(this._ref);
  final Ref _ref;

  Future<Outcome<TwoStepSetup>> start({required String password}) => write(
    _ref,
    (api) => api.session.startMyTwoStep(body: StartMyTwoStepRequest(password: PasswordAgain(password))),
    after: (setup) {
      if (setup == null) _state.reread();
    },
    busyWords: true,
  );

  Future<Outcome<RecoveryCodes>> confirm({required String code}) => write(
    _ref,
    (api) => api.session.confirmMyTwoStep(body: ConfirmMyTwoStepRequest(code: TwoStepCode(code))),
    after: _made,
    busyWords: true,
  );

  Future<Outcome<RecoveryCodes>> newCodes({required String password, required String code}) => write(
    _ref,
    (api) => api.session.replaceMyRecoveryCodes(body: _proof(password, code)),
    after: _made,
    busyWords: true,
  );

  Future<Outcome<void>> turnOff({required String password, required String code}) {
    var isOff = false;
    return write<void>(
      _ref,
      (api) async {
        await api.session.turnOffMyTwoStep(body: _proof(password, code));
        isOff = true;
      },
      after: (_) {
        isOff ? _state.put(const TwoStep(enabled: false)) : _state.reread();
        _members.reread();
      },
      busyWords: true,
    );
  }

  MyTwoStep get _state => _ref.read(myTwoStepProvider.notifier);
  HouseholdMembers get _members => _ref.read(householdMembersProvider.notifier);

  void _made(RecoveryCodes? made) {
    made == null ? _state.reread() : _state.put(TwoStep(enabled: true, recoveryCodesLeft: made.recoveryCodes.length));
    _members.reread();
  }

  static TwoStepProofRequest _proof(String password, String code) =>
      TwoStepProofRequest(password: PasswordAgain(password), code: TwoStepCode(code));
}
