package service

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// ErrWrongPassword: the password given again is not the signed-in member's.
// The request creates and sends nothing, and the member stays signed in.
var ErrWrongPassword = errors.New("the password is not the signed-in member's")

// ConfirmPassword asks the signed-in member for their own current password
// again (docs/product.md, "Devices", "The password, asked again"). The
// operations that ask for it open a way into the household that outlasts the
// session (creating an agent token, inviting a member) or change how the
// member signs in (OwnAccountService). It
// returns nil for the right password, ErrWrongPassword for another one, and a
// *TooManyError while the device waits.
//
// Wrong tries are counted on the device row of the session making the request,
// with the ladder (deviceRule) and the count of that device's wrong tries at
// sign-in, so the two share one count in both directions: five in a row and it
// waits 1 minute, then 2, 4, 8 and at most 15; a right password here or at
// sign-in, or an hour without a wrong try, starts again. As at sign-in
// (signInRemembered), a try is counted before the password is hashed and under
// the row's lock, so tries sent together cannot exceed the ladder; one made
// during a pause is refused without being hashed; hashing is admitted through
// the same queue (Passwords.AdmitRemembered); and a try that never reached the
// check is given back. Only a right password clears the count: replacing a
// session without one (SignOutOthers) keeps it. The work is bookkeeping about
// the password, not an effect for the member, so what settles a try is not held
// to the session being on; the counting is (it is a write of the request's own
// transaction: a session that ended counts nothing).
//
// Nothing about the count is returned or logged beyond what sign-in logs
// (the device's id when a pause starts), and never the password. The caller
// runs it before any effect of its own and before the transaction whose
// final check covers the whole operation.
func (s *AccountService) ConfirmPassword(ctx context.Context, password string) error {
	_, err := s.confirmPassword(ctx, password)
	return err
}

// confirmedPassword is what a right password was checked against: a change
// that depends on it holds the credential to the same verifier in its own
// transaction (CredentialRepository.HoldVerifier).
type confirmedPassword struct {
	credential store.Credential
	deviceID   uuid.UUID
}

// confirmPassword is ConfirmPassword, and says what the password was checked
// against.
func (s *AccountService) confirmPassword(ctx context.Context, password string) (confirmedPassword, error) {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return confirmedPassword{}, errNotSignedIn
	}
	now := s.now()
	var (
		dev     store.Device
		cred    store.Credential
		counted store.Tries
	)
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if cred, err = s.Credentials.GetByMember(ctx, id.MemberID); err != nil {
			return err
		}
		session, err := s.Sessions.Get(ctx, id.SessionKey)
		if err != nil {
			return err
		}
		if dev, err = s.Devices.GetForUpdate(ctx, id.MemberID, session.DeviceID); err != nil {
			return err
		}
		if counted, err = s.countDeviceTry(ctx, dev, now); err != nil {
			return err
		}
		return s.Devices.SaveTries(ctx, dev.ID, counted)
	})
	if errors.Is(err, store.ErrNotFound) {
		// The member or their device was removed while this request was on its
		// way, and the session with them.
		return confirmedPassword{}, auth.ErrNotSignedIn
	}
	if err != nil {
		return confirmedPassword{}, err
	}

	right, err := s.checkDevicePassword(ctx, dev.ID, password, cred)
	if err == nil && !right {
		return confirmedPassword{}, ErrWrongPassword
	}
	s.settleDevice(ctx, dev, counted, err == nil)
	if err != nil {
		return confirmedPassword{}, err
	}
	return confirmedPassword{credential: cred, deviceID: dev.ID}, nil
}

// confirmAsAtSignIn checks the password of the member cred belongs to for a
// request that has no session (OwnAccountService.ConfirmEmailChange): nil for
// the right one, ErrWrongPassword for another. The try is counted as an
// ordinary one at signing in with cred's email (SignIn), in the same counts and
// with the same pauses, so it is no other place to guess a password.
func (s *AccountService) confirmAsAtSignIn(ctx context.Context, cred store.Credential, password string, client Client) error {
	try, err := s.countTry(ctx, LimitSignIn, s.signInLimits(client, cred.Email), s.now())
	if err != nil {
		return err
	}
	right, err := s.checkPassword(ctx, password, cred, true, client)
	if err != nil {
		// Never compared: given back as SignIn does.
		try.giveBack(ctx, triesPair, triesEmail)
		return err
	}
	if !right {
		return ErrWrongPassword
	}
	try.right(ctx)
	return nil
}
