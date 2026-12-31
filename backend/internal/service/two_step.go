package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a change of two-step sign-in is refused.
var (
	// ErrTwoStepOn: it is on already.
	ErrTwoStepOn = errors.New("two-step sign-in is on already")
	// ErrTwoStepOff: it is off.
	ErrTwoStepOff = errors.New("two-step sign-in is off")
	// ErrTwoStepSetupOver: no set-up waits for a code. It ran out, or there was
	// none.
	ErrTwoStepSetupOver = errors.New("no set-up of two-step sign-in waits for a code")
	// ErrOwnTwoStep: the owner resets their own, which they turn off on Me.
	ErrOwnTwoStep = errors.New("the owner cannot turn off their own two-step sign-in this way")
)

const (
	// TwoStepSetupLifetime is how long a set-up waits for its first code.
	TwoStepSetupLifetime = 15 * time.Minute

	// LimitTwoStepRemoval names the limit on the owner turning it off for
	// others.
	LimitTwoStepRemoval = "two_step_removal"
	twoStepRemovalMax   = 10
	twoStepRemovalEvery = time.Hour
)

// keyActingOwner is the log key of the owner who changed something of another
// member's.
const keyActingOwner = "owner_id"

// TwoStepService turns two-step sign-in on and off (docs/product.md, "Two-step
// sign-in"). A member does it for themselves; the household's owner can turn it
// off for another member, and nobody can turn it on for anyone else.
type TwoStepService struct {
	accounts *AccountService
	removals *requestLimiter
}

// NewTwoStepService returns the service.
func NewTwoStepService(accounts *AccountService) *TwoStepService {
	return &TwoStepService{accounts: accounts, removals: newRequestLimiter(accounts.Limits, "two_step_removals")}
}

// TwoStepState is what a member is shown of their two-step sign-in.
type TwoStepState struct {
	On bool
	// RecoveryCodesLeft is how many still work, while it is on.
	RecoveryCodesLeft int
}

// TwoStepSetup is the secret of a set-up, which is shown this once.
type TwoStepSetup struct {
	Secret, URI string
	ExpiresAt   time.Time
}

// State returns the signed-in member's own. A set-up that waits is not on.
func (s *TwoStepService) State(ctx context.Context) (TwoStepState, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return TwoStepState{}, errNotSignedIn
	}
	a := s.accounts
	var out TwoStepState
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if out.On, err = a.hasTwoStep(ctx, id.MemberID); err != nil || !out.On {
			return err
		}
		out.RecoveryCodesLeft, err = a.TwoStep.CountRecoveryCodes(ctx, id.MemberID)
		return err
	})
	return out, err
}

// Start makes a secret for the signed-in member, given their password
// (ErrWrongPassword; *TooManyError while the device waits), in place of the one
// of an earlier set-up. Nothing is on until Confirm. ErrTwoStepOn when it is
// on.
func (s *TwoStepService) Start(ctx context.Context, password string) (TwoStepSetup, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return TwoStepSetup{}, errNotSignedIn
	}
	a := s.accounts
	if err := s.require(ctx, id.MemberID, false); err != nil {
		return TwoStepSetup{}, err
	}
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return TwoStepSetup{}, err
	}
	secret, err := newTOTPSecret()
	if err != nil {
		return TwoStepSetup{}, err
	}
	now := a.now()
	var email string
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.holdConfirmed(ctx, confirmed.credential); err != nil {
			return err
		}
		err := a.TwoStep.PutSetup(ctx, id.MemberID, secret, now, now.Add(TwoStepSetupLifetime))
		if errors.Is(err, store.ErrNotFound) {
			return ErrTwoStepOn
		} else if err != nil {
			return err
		}
		me, err := a.load(ctx, id.MemberID)
		email = me.Email
		return err
	})
	if err != nil {
		return TwoStepSetup{}, err
	}
	return TwoStepSetup{Secret: base32Plain.EncodeToString(secret), URI: totpURI(secret, email), ExpiresAt: now.Add(TwoStepSetupLifetime)}, nil
}

// Confirm turns the signed-in member's set-up on, given a code that their
// authenticator app made from its secret, and returns their recovery codes: the
// only time they are shown. Whoever has the code has started the set-up, which
// asked for the password. A wrong code (ErrWrongCode) counts as a wrong password
// on the device, and the set-up goes on. ErrTwoStepSetupOver when none waits.
func (s *TwoStepService) Confirm(ctx context.Context, code string) ([]string, error) {
	a := s.accounts
	try, err := a.countOwnTry(ctx)
	if err != nil {
		return nil, err
	}
	memberID := try.cred.MemberID
	codes, hashes, err := newRecoveryCodes()
	if err != nil {
		a.settleDevice(ctx, try.dev, try.counted, false)
		return nil, err
	}
	var (
		me    Me
		wrong bool
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.holdConfirmed(ctx, try.cred); errors.Is(err, ErrWrongPassword) {
			// The password was changed since, which ended the set-up.
			return ErrTwoStepSetupOver
		} else if err != nil {
			return err
		}
		now := a.now()
		two, err := a.TwoStep.Get(ctx, memberID)
		switch {
		case errors.Is(err, store.ErrNotFound):
			return ErrTwoStepSetupOver
		case err != nil:
			return err
		case two.ConfirmedAt != nil:
			return ErrTwoStepOn
		case two.ExpiresAt == nil || !now.Before(*two.ExpiresAt):
			return ErrTwoStepSetupOver
		}
		digits, ok := appCode(code)
		var step int64
		if ok {
			step, ok = matchTOTP(two.Secret, digits, now, two.LastStep)
		}
		if !ok {
			wrong = true
			return nil
		}
		if err := a.TwoStep.Confirm(ctx, memberID, step, now); err != nil {
			return err
		}
		if err := a.TwoStep.ReplaceRecoveryCodes(ctx, memberID, hashes); err != nil {
			return err
		}
		if err := a.Members.Advance(ctx, memberID, now); err != nil {
			return err
		}
		me, err = a.load(ctx, memberID)
		return err
	})
	if err == nil && wrong {
		return nil, ErrWrongCode
	}
	a.settleDevice(ctx, try.dev, try.counted, err == nil)
	if err != nil {
		return nil, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "two-step sign-in turned on", memberAttr(memberID))
	a.twoStepChanged(ctx, me)
	return codes, nil
}

// TurnOff removes the signed-in member's secret and recovery codes, given their
// password and a code, one of their recovery codes too. The errors are those of
// withCode.
func (s *TwoStepService) TurnOff(ctx context.Context, password, code string) error {
	a := s.accounts
	me, taken, err := s.withCode(ctx, password, code, true, func(ctx context.Context, memberID uuid.UUID) error {
		on, err := a.TwoStep.Delete(ctx, memberID)
		if err == nil && !on {
			return ErrTwoStepOff
		}
		return err
	})
	if err != nil {
		return err
	}
	log := observability.FromContext(ctx)
	if taken == codeOfRecovery {
		log.LogAttrs(ctx, slog.LevelInfo, "recovery code used", memberAttr(me.Member.ID))
	}
	log.LogAttrs(ctx, slog.LevelInfo, "two-step sign-in turned off", memberAttr(me.Member.ID))
	a.twoStepChanged(ctx, me)
	return nil
}

// ReplaceRecoveryCodes makes the signed-in member new recovery codes in place of
// all they have, given their password and a code of their authenticator app. The
// errors are those of withCode.
func (s *TwoStepService) ReplaceRecoveryCodes(ctx context.Context, password, code string) ([]string, error) {
	a := s.accounts
	codes, hashes, err := newRecoveryCodes()
	if err != nil {
		return nil, err
	}
	me, _, err := s.withCode(ctx, password, code, false, func(ctx context.Context, memberID uuid.UUID) error {
		return a.TwoStep.ReplaceRecoveryCodes(ctx, memberID, hashes)
	})
	if err != nil {
		return nil, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "recovery codes replaced", memberAttr(me.Member.ID))
	a.publish(ctx, events.ToMember(me.Member.ID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	return codes, nil
}

// withCode runs act in the transaction that uses up the code, for the signed-in
// member who gives their password and a code (with recovery, also a recovery
// code). The two are one try, counted on the device as a wrong password is
// (*TooManyError while it waits, or while the codes of the member's app do), and
// only both right start the count again.
// ErrTwoStepOff, ErrWrongPassword or ErrWrongCode, and then nothing is done.
func (s *TwoStepService) withCode(ctx context.Context, password, code string, recovery bool, act func(ctx context.Context, memberID uuid.UUID) error) (Me, acceptedCode, error) {
	a := s.accounts
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, codeWrong, errNotSignedIn
	}
	if err := s.require(ctx, id.MemberID, true); err != nil {
		return Me{}, codeWrong, err
	}
	try, err := a.countOwnTry(ctx)
	if err != nil {
		return Me{}, codeWrong, err
	}
	right, err := a.checkDevicePassword(ctx, try.dev.ID, password, try.cred)
	if err != nil {
		a.settleDevice(ctx, try.dev, try.counted, false)
		return Me{}, codeWrong, err
	}
	if !right {
		return Me{}, codeWrong, ErrWrongPassword
	}
	var (
		me    Me
		taken acceptedCode
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.holdConfirmed(ctx, try.cred); err != nil {
			return err
		}
		var err error
		if taken, err = a.takeCode(ctx, id.MemberID, code, recovery); err != nil || taken == codeWrong {
			return err
		}
		if err := act(ctx, id.MemberID); err != nil {
			return err
		}
		if err := a.Members.Advance(ctx, id.MemberID, a.now()); err != nil {
			return err
		}
		me, err = a.load(ctx, id.MemberID)
		return err
	})
	if err == nil && taken == codeWrong {
		return Me{}, codeWrong, ErrWrongCode
	}
	a.settleDevice(ctx, try.dev, try.counted, err == nil)
	return me, taken, err
}

// require refuses with ErrTwoStepOff or ErrTwoStepOn when the member's is not as
// wanted, before anything is asked of them.
func (s *TwoStepService) require(ctx context.Context, memberID uuid.UUID, wanted bool) error {
	var on bool
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		on, err = s.accounts.hasTwoStep(ctx, memberID)
		return err
	})
	switch {
	case err != nil:
		return err
	case on && !wanted:
		return ErrTwoStepOn
	case !on && wanted:
		return ErrTwoStepOff
	}
	return nil
}

// TurnOffFor removes another member's secret and recovery codes, for the
// household's owner (ErrNotOwner), given the owner's password (ErrWrongPassword;
// *TooManyError while the device waits, or when it was done too often). The
// member stays signed in where they are. ErrOwnTwoStep for the owner themselves,
// ErrMemberNotFound for nobody of the household, ErrTwoStepOff when it is off.
func (s *TwoStepService) TurnOffFor(ctx context.Context, memberID uuid.UUID, password string) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	a := s.accounts
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if _, err := requireOwner(ctx, a.Members); err != nil {
			return err
		}
		if memberID == id.MemberID {
			return ErrOwnTwoStep
		}
		if _, err := a.Members.Get(ctx, memberID); errors.Is(err, store.ErrNotFound) {
			return ErrMemberNotFound
		} else if err != nil {
			return err
		}
		on, err := a.hasTwoStep(ctx, memberID)
		if err == nil && !on {
			return ErrTwoStepOff
		}
		return err
	})
	if err != nil {
		return err
	}
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return err
	}
	giveBack, err := s.removals.count(ctx, a.now(),
		requestLimit{name: LimitTwoStepRemoval, per: perHousehold, max: twoStepRemovalMax, window: twoStepRemovalEvery})
	if err != nil {
		return err
	}
	var me Me
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		// The owner's row, then the member's, as a handover takes them.
		if err := holdOwner(ctx, a.Members, id.MemberID); err != nil {
			return err
		}
		if err := a.Members.HoldExclusive(ctx, memberID); errors.Is(err, store.ErrNotFound) {
			return ErrMemberNotFound
		} else if err != nil {
			return err
		}
		if err := a.Credentials.HoldVerifier(ctx, id.MemberID, confirmed.credential.PasswordHash); errors.Is(err, store.ErrNotFound) {
			return ErrWrongPassword
		} else if err != nil {
			return err
		}
		var err error
		me, err = a.removeTwoStep(ctx, memberID)
		return err
	})
	if err != nil {
		giveBack()
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "two-step sign-in turned off by the owner",
		memberAttr(memberID), slog.String(keyActingOwner, id.MemberID.String()))
	a.twoStepChanged(ctx, me)
	return nil
}

// removeTwoStep deletes the member's secret, recovery codes and waiting
// sign-ins, inside a transaction that holds their row. ErrTwoStepOff when it was
// not on.
func (s *AccountService) removeTwoStep(ctx context.Context, memberID uuid.UUID) (Me, error) {
	on, err := s.TwoStep.Delete(ctx, memberID)
	if err != nil {
		return Me{}, err
	}
	if !on {
		return Me{}, ErrTwoStepOff
	}
	if err := s.Members.Advance(ctx, memberID, s.now()); err != nil {
		return Me{}, err
	}
	return s.load(ctx, memberID)
}

// TurnOffByCommand turns two-step sign-in off for the member who signs in with
// email, for the server's command: whoever runs it runs the server.
// ErrInvalidEmail, ErrMemberNotFound when nobody signs in with it, or
// ErrTwoStepOff. Open screens show it when they next read.
func (s *TwoStepService) TurnOffByCommand(ctx context.Context, email string) error {
	email, err := StoredEmail(email)
	if err != nil {
		return ErrInvalidEmail
	}
	a := s.accounts
	var me Me
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		cred, err := a.Credentials.FindByEmail(ctx, email)
		if err != nil {
			return err
		}
		if err := a.Members.HoldExclusive(ctx, cred.MemberID); err != nil {
			return err
		}
		me, err = a.removeTwoStep(ctx, cred.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return ErrMemberNotFound
	}
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "two-step sign-in turned off by the server command", memberAttr(me.Member.ID))
	return nil
}

// twoStepChanged tells the member's screens, and the household's list of
// members, that it was turned on or off.
func (s *AccountService) twoStepChanged(ctx context.Context, me Me) {
	s.publish(ctx, events.ToMember(me.Member.ID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	s.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeMembersChanged})
}
