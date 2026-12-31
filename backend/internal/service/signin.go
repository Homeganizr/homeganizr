package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/device"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// SignIn signs a member in with their email and password, and starts a new
// session. A wrong password and an unknown email take the same time, count
// the same and get the same ErrInvalidCredentials. Too many wrong tries
// (tries.go) get a *TooManyError until the pause is over, without the
// password being checked and without being counted; so does a try that finds
// the hashing queue full (Passwords.Admit). The email is looked up and
// counted in its stored form (StoredEmail), so every spelling of one address
// is the same account and the same count. An email that has no stored form,
// which no account can have, counts as a wrong try from the network address
// and gets ErrInvalidEmail.
func (s *AccountService) SignIn(ctx context.Context, email, password string, client Client) (SignedIn, error) {
	return s.signIn(ctx, email, password, client, nil)
}

// opener is what a sign-in is for when it is not for a session: the approval of
// an assistant (connect.go). It runs in the transaction that found the password,
// and the code of a member who has two-step sign-in on, right, with the member's
// row held; the sign-in then starts no session and remembers no device. Tries
// count as they do for a session.
type opener func(ctx context.Context, memberID uuid.UUID) error

// signIn is SignIn, or with open a sign-in for something else: its SignedIn is
// then empty, or holds the way to the second step.
func (s *AccountService) signIn(ctx context.Context, email, password string, client Client, open opener) (SignedIn, error) {
	// It acts for nobody yet, whatever session the browser still holds.
	ctx = auth.Without(ctx)
	now := s.now()
	email, err := StoredEmail(email)
	if err != nil {
		if _, err := s.countTry(ctx, LimitSignIn, s.clientTryLimits(client), now); err != nil {
			return SignedIn{}, err
		}
		return SignedIn{}, ErrInvalidEmail
	}
	// A browser that presents the marker of a device of this email's member
	// signs in on the remembered path, which counts its tries on the device
	// (devices.go). Any other request, whatever it presents, is an ordinary
	// one.
	if len(device.From(ctx).Markers) > 0 {
		if out, handled, err := s.signInRemembered(ctx, email, password, now, open); handled {
			return out, err
		}
	}
	try, err := s.countTry(ctx, LimitSignIn, s.signInLimits(client, email), now)
	if err != nil {
		return SignedIn{}, err
	}
	cred, known, err := s.findCredential(ctx, email)
	if err != nil {
		// The database failed: that says nothing against anybody.
		try.giveBack(ctx, triesNetwork, triesAddress, triesPair, triesEmail)
		return SignedIn{}, err
	}
	right, err := s.checkPassword(ctx, password, cred, known, client)
	if err != nil {
		// The password was never compared: the try is given back to the
		// member's own counts, so that a member retrying during a flood is not
		// paused by it. It stays counted on the address and the network, so
		// that a flood pauses its own networks.
		try.giveBack(ctx, triesPair, triesEmail)
		return SignedIn{}, err
	}
	if !right {
		return SignedIn{}, ErrInvalidCredentials
	}
	if err := s.countSharedSignIn(ctx, client, now); err != nil {
		try.right(ctx)
		return SignedIn{}, err
	}
	out, err := s.openSession(ctx, cred, nil, now, open)
	switch {
	case errors.Is(err, ErrInvalidCredentials):
		// Refused as for a wrong password (the member was removed, or the
		// password changed, since it was checked): the try stays counted.
	case out.SecondStep != nil, err != nil && s.needsCode(ctx, cred.MemberID):
		// With two-step sign-in a right password is given back and no more:
		// only the code starts the count again (CompleteSignIn), or each
		// password would buy more guesses at the code.
		try.giveBack(ctx, triesNetwork, triesAddress, triesPair, triesEmail)
	default:
		// Any other failure says nothing against the password.
		try.right(ctx)
	}
	return out, err
}

// findCredential looks up how the member with email signs in; known is false
// when no member has it.
func (s *AccountService) findCredential(ctx context.Context, email string) (cred store.Credential, known bool, err error) {
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		cred, err = s.Credentials.FindByEmail(ctx, email)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return store.Credential{}, false, nil
	}
	return cred, err == nil, err
}

// checkPassword tells whether password is that of cred, or takes as long to
// say no when no member is known. An error means that nothing was compared: a
// *TooManyError when the hashing queue is full. It runs outside any
// transaction: hashing is slow, and must not hold a connection or a lock.
func (s *AccountService) checkPassword(ctx context.Context, password string, cred store.Credential, known bool, client Client) (bool, error) {
	release, err := s.admit(ctx, LimitSignIn, client.Address)
	if err != nil {
		return false, err
	}
	defer release()
	if !known {
		return false, s.Passwords.VerifyNobody(ctx, password)
	}
	return s.Passwords.Verify(ctx, password, cred.PasswordHash)
}

// openSession starts a session for the member whose password was right, on
// known when they signed in from a remembered device. ErrInvalidCredentials
// when the password no longer opens one: since it was checked, the member was
// removed, the password was changed, or the device was forgotten. For a member
// who has two-step sign-in on it starts none: it returns the way to the second
// step. With open it runs that in place of starting one.
func (s *AccountService) openSession(ctx context.Context, cred store.Credential, known *store.Device, now time.Time, open opener) (SignedIn, error) {
	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedIn{}, err
	}
	ctx = auth.With(ctx, auth.Identity{MemberID: cred.MemberID, SessionKey: tokenHash})
	var (
		me     Me
		grant  deviceGrant
		second *SecondStep
	)
	// The session is made here, or none is: this work is not held to it.
	err = s.Tx.Do(auth.WithoutSessionGuard(ctx), func(ctx context.Context) error {
		// The member's row is held to take turns with the member's other
		// sign-ins, which count their devices (startSession), and before the
		// credential, as a reset takes them. Holding the credential until
		// commit makes a reset that starts now wait, and then end this session
		// with the others.
		if err := s.Members.HoldExclusive(ctx, cred.MemberID); err != nil {
			return err
		}
		if err := s.Credentials.HoldVerifier(ctx, cred.MemberID, cred.PasswordHash); err != nil {
			return err
		}
		on, err := s.hasTwoStep(ctx, cred.MemberID)
		if err != nil {
			return err
		}
		if on {
			second, err = s.beginSecondStep(ctx, cred.MemberID, known, now)
			return err
		}
		if open != nil {
			return open(ctx, cred.MemberID)
		}
		if grant, err = s.startSession(ctx, cred.MemberID, tokenHash, now, known); err != nil {
			return err
		}
		me, err = s.load(ctx, cred.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return SignedIn{}, ErrInvalidCredentials
	}
	if err != nil {
		return SignedIn{}, err
	}
	if second != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "sign-in waits for a code", memberAttr(cred.MemberID))
		return SignedIn{SecondStep: second}, nil
	}
	if open != nil {
		return SignedIn{}, nil
	}
	s.sessionStarted(ctx, cred.MemberID, grant)
	attrs := []slog.Attr{slog.String(observability.KeyMemberID, cred.MemberID.String())}
	if known != nil {
		attrs = append(attrs, slog.String(observability.KeyDeviceID, grant.deviceID.String()))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member signed in", attrs...)
	return SignedIn{Me: me, Token: token}, nil
}

// Which bound of the hashing queue refused a request (log only).
const (
	hashingQueue   = "hashing_queue"
	hashingAddress = "hashing_per_address"
)

// hashingRetryAfter is the wait a refusal by the hashing queue announces:
// the queue drains in well under a second.
const hashingRetryAfter = time.Second

// hashingWarnEvery is how often, at most, each bound of the hashing queue
// logs its refusals: a flood is refused thousands of times a minute.
const hashingWarnEvery = time.Minute

// keyRefused is the log key of how many refusals a Warn stands for.
const keyRefused = "refused"

// admit takes a place in the hashing queue for a request from client, or
// refuses it with a *TooManyError of limit. Refusals are logged at Warn, at
// most once per hashingWarnEvery for each bound, with how many there were
// since the last line.
func (s *AccountService) admit(ctx context.Context, limit, client string) (func(), error) {
	release, err := s.Passwords.Admit(client)
	if err == nil {
		return release, nil
	}
	busy := errors.Is(err, ErrHashingClientBusy)
	which := hashingQueue
	if busy {
		which = hashingAddress
	}
	if n := s.hashingWarn.note(which, s.now()); n > 0 {
		log := observability.FromContext(ctx)
		attrs := []slog.Attr{slog.String(keyLimit, which), slog.Int(keyRefused, n)}
		if busy {
			log.LogAttrs(ctx, slog.LevelWarn, "password hashing refused: too many from one address", attrs...)
		} else {
			log.LogAttrs(ctx, slog.LevelWarn, "password hashing refused: queue full", attrs...)
		}
	}
	return nil, &TooManyError{Limit: limit, RetryAfter: hashingRetryAfter}
}
