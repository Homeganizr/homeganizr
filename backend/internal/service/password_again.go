package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// ErrWrongPassword: the password given again is not the signed-in member's.
// The request creates and sends nothing, and the member stays signed in.
var ErrWrongPassword = errors.New("the password is not the signed-in member's")

// errNoDevices: the service was built without the devices repository, which
// is where a password try is counted. The password is then not checked at
// all: unlimited tries are never an option, so this is a refusal that
// answers as a server error and says so in the log.
var errNoDevices = errors.New("the password cannot be asked again: the service was built without the devices repository")

// ConfirmPassword asks the signed-in member for their own current password
// again (docs/product.md, "Devices", "The password, asked again"). Two
// operations ask for it, because each opens a way into the household that
// outlasts the session: creating an agent token and inviting a member. It
// returns nil for the right password, ErrWrongPassword for another one, and a
// *TooManyError while the device waits.
//
// Wrong tries are counted on the device row of the session making the
// request, with the ladder (deviceRule) and the count of that device's
// wrong tries at sign-in, so the two share one count in both directions: five
// in a row and it waits 1 minute, then 2, 4, 8 and at most 15; a right password
// here or at sign-in, or an hour without a wrong try, starts again. As at
// sign-in (signInRemembered), a try is counted before the password is hashed
// and under the row's lock, so tries sent together cannot exceed the ladder;
// one made during a pause is refused without being hashed; hashing is
// admitted through the same queue (Passwords.AdmitRemembered); and a try
// that never reached the check is given back. Only a
// right password clears the count: replacing a session without one
// (SignOutOthers) keeps it. The service must have the devices repository: a
// service built without it refuses (errNoDevices), it never checks a
// password with no count of tries. The work is bookkeeping
// about the password, not an effect for the member, so what settles a try
// is not held to the session being on; the counting is (it is a write of
// the request's own transaction: a session that ended counts nothing).
//
// A session that has no device (an older version made it during a rolling
// deploy, and renewal has not given it one yet) is given one first, as
// renewal does, so that its tries are counted and never free.
//
// Nothing about the count is returned or logged beyond what sign-in logs
// (the device's id when a pause starts), and never the password. The caller
// runs it before any effect of its own and before the transaction whose
// final check covers the whole operation.
func (s *AccountService) ConfirmPassword(ctx context.Context, password string) error {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return errNotSignedIn
	}
	if s.Devices == nil {
		return errNoDevices // never check a password with no count of tries
	}
	now := s.now()
	var (
		dev     store.Device
		cred    store.Credential
		counted store.Tries
	)
	err := s.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		if cred, err = s.Credentials.GetByMember(ctx, id.MemberID); err != nil {
			return err
		}
		deviceID, err := s.deviceOfSession(ctx, id.SessionKey, now)
		if err != nil {
			return err
		}
		if dev, err = s.Devices.LockOwn(ctx, id.MemberID, deviceID); err != nil {
			return err
		}
		if counted, err = s.countDeviceTry(ctx, dev, now); err != nil {
			return err
		}
		return s.Devices.SaveOwnTries(ctx, id.MemberID, dev.ID, counted)
	})
	if errors.Is(err, store.ErrNotFound) {
		// The member or their device was removed while this request was on its
		// way, and the session with them.
		return auth.ErrNotSignedIn
	}
	if err != nil {
		return err
	}

	right, err := s.checkDevicePassword(ctx, dev.ID, password, cred)
	if err == nil && !right {
		return ErrWrongPassword
	}
	s.settleOwnDevice(ctx, id.MemberID, dev, counted, err == nil)
	return err
}

// deviceOfSession returns the device a session belongs to, in the household
// transaction of ctx, giving the session one when it has none (the way
// identify does at renewal). auth.ErrNotSignedIn when the session is gone.
func (s *AccountService) deviceOfSession(ctx context.Context, tokenHash []byte, now time.Time) (uuid.UUID, error) {
	for range 2 { // the second look: another request gave it one first
		deviceID, err := s.Devices.OfSession(ctx, tokenHash)
		if err == nil {
			return deviceID, nil
		}
		if !errors.Is(err, store.ErrNotFound) {
			return uuid.Nil, err
		}
		newID, err := uuid.NewV7()
		if err != nil {
			return uuid.Nil, err
		}
		if _, err := s.Devices.AdoptSession(ctx, tokenHash, newID, now); err != nil {
			return uuid.Nil, err
		}
	}
	return uuid.Nil, auth.ErrNotSignedIn
}

// settleOwnDevice settles a try counted on the member's own device dev
// (settledTries). A device that is gone has nothing to give back. A failure
// is logged at Warn, and the try then stays counted.
func (s *AccountService) settleOwnDevice(ctx context.Context, memberID uuid.UUID, dev store.Device, counted store.Tries, right bool) {
	settling, cancel := context.WithTimeout(context.WithoutCancel(ctx), settleTimeout)
	defer cancel()
	err := s.HouseholdTx.Do(auth.WithoutSessionGuard(settling), func(ctx context.Context) error {
		d, err := s.Devices.LockOwn(ctx, memberID, dev.ID)
		if err != nil {
			return err
		}
		return s.Devices.SaveOwnTries(ctx, memberID, dev.ID, settledTries(d.Tries, dev.Tries, counted, right))
	})
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "password try not given back",
			slog.String(observability.KeyMemberID, memberID.String()), slog.String(observability.KeyDeviceID, dev.ID.String()), observability.Err(err))
	}
}
