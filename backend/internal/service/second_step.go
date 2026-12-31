package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/device"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The second step of signing in, for a member who has two-step sign-in on
// (docs/product.md, "Two-step sign-in"). The right password, at sign-in or at
// a reset link, starts no session: it gives the browser a proof, in two halves
// (one in the answer, one in a cookie that scripts cannot read), which is good
// for CompleteSignIn alone.
const (
	// SecondStepLifetime is how long the proof works.
	SecondStepLifetime = 5 * time.Minute
	// secondStepTries is how many wrong codes end it.
	secondStepTries = 5

	// LimitTwoStepCodes names the limit on the wrong codes of a member's
	// authenticator app: freeWrongCodes since the last right one, then each
	// further one makes the next wait, for firstCodeWait at first, twice as long
	// each time, up to maxCodeWait. Neither time nor a new password starts the
	// count again: whoever knows the password could otherwise guess for as long
	// as they like, and one code in some 300,000 is right.
	LimitTwoStepCodes = "two_step_codes"
	freeWrongCodes    = 10
	firstCodeWait     = 15 * time.Minute
	maxCodeWait       = 24 * time.Hour
)

// codeWait is how long the next code of the app waits after wrong ones.
func codeWait(wrong int) time.Duration {
	if wrong < freeWrongCodes {
		return 0
	}
	// Seven doublings are past the maximum.
	return min(firstCodeWait<<min(wrong-freeWrongCodes, 7), maxCodeWait)
}

// Why a code is refused.
var (
	// ErrSecondStepOver: the sign-in does not wait for a code any more, or not
	// from this browser. The member starts again with their password.
	ErrSecondStepOver = errors.New("the sign-in does not wait for a code any more")
	// ErrWrongCode: neither a code of the member's authenticator app that is
	// good now and was not used, nor (where one is taken) one of their recovery
	// codes.
	ErrWrongCode = errors.New("the code is not right")
)

// errSecondStepSkipped is a session about to start for a member who has
// two-step sign-in on, without their code: a fault of the server.
var errSecondStepSkipped = errors.New("a session cannot start without the second step")

// SecondStep is what a right password gives a member who has two-step sign-in
// on, in place of a session.
type SecondStep struct {
	// Proof goes in the answer, Cookie in the cookie of the second step.
	Proof, Cookie string
	ExpiresAt     time.Time
}

// hasTwoStep tells, inside a transaction, whether the member has two-step
// sign-in on.
func (s *AccountService) hasTwoStep(ctx context.Context, memberID uuid.UUID) (bool, error) {
	two, err := s.TwoStep.Get(ctx, memberID)
	if errors.Is(err, store.ErrNotFound) {
		return false, nil
	}
	return err == nil && two.ConfirmedAt != nil, err
}

// needsCode is hasTwoStep outside a transaction, to settle the try of a right
// password whose sign-in failed: true also when it cannot be told, so that no
// failure ever starts a count of wrong codes again. It runs even when the client
// has gone away.
func (s *AccountService) needsCode(ctx context.Context, memberID uuid.UUID) bool {
	ctx, cancel := context.WithTimeout(auth.WithoutSessionGuard(context.WithoutCancel(ctx)), settleTimeout)
	defer cancel()
	needed := true
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		needed, err = s.hasTwoStep(ctx, memberID)
		return err
	})
	return needed || err != nil
}

// beginSecondStep stores a sign-in that waits for the member's code, inside a
// transaction that holds the member's row. known is the remembered device the
// password was given from, if any.
func (s *AccountService) beginSecondStep(ctx context.Context, memberID uuid.UUID, known *store.Device, now time.Time) (*SecondStep, error) {
	proof, proofHash, err := newSessionToken()
	if err != nil {
		return nil, err
	}
	cookie, cookieHash, err := newSessionToken()
	if err != nil {
		return nil, err
	}
	step := store.NewSecondStep{ProofHash: proofHash, CookieHash: cookieHash, MemberID: memberID, At: now, ExpiresAt: now.Add(SecondStepLifetime)}
	if known != nil {
		step.DeviceID = &known.ID
	}
	if err := s.TwoStep.CreateSecondStep(ctx, step); err != nil {
		return nil, err
	}
	return &SecondStep{Proof: proof, Cookie: cookie, ExpiresAt: step.ExpiresAt}, nil
}

// acceptedCode is which kind of code was right.
type acceptedCode int

const (
	codeWrong acceptedCode = iota
	codeOfApp
	codeOfRecovery
)

// takeCode uses up the code the member typed: one of their authenticator app,
// or with recovery one of their recovery codes. It runs inside a transaction
// that holds the member's row, so that of two requests with one code a single
// one finds it unused. ErrTwoStepOff when the member has no two-step sign-in.
//
// A wrong code of the app is counted for the member, and after too many the next
// one is not looked at for a while (*TooManyError of LimitTwoStepCodes). Only
// someone who gave the right password gets here, so a stranger cannot make the
// member wait. A recovery code is too long to guess: it never waits, and stays
// the way in for a member whose codes do.
func (s *AccountService) takeCode(ctx context.Context, memberID uuid.UUID, typed string, recovery bool) (acceptedCode, error) {
	two, err := s.TwoStep.Get(ctx, memberID)
	if errors.Is(err, store.ErrNotFound) || (err == nil && two.ConfirmedAt == nil) {
		return codeWrong, ErrTwoStepOff
	}
	if err != nil {
		return codeWrong, err
	}
	if code, ok := appCode(typed); ok {
		// The time is read here: the wait for the member's row can be long.
		now := s.now()
		if two.CodesWaitUntil != nil && now.Before(*two.CodesWaitUntil) {
			return codeWrong, &TooManyError{Limit: LimitTwoStepCodes, RetryAfter: two.CodesWaitUntil.Sub(now)}
		}
		step, ok := matchTOTP(two.Secret, code, now, two.LastStep)
		if !ok {
			return codeWrong, s.countWrongCode(ctx, two, now)
		}
		err := s.TwoStep.UseCode(ctx, memberID, step)
		if errors.Is(err, store.ErrNotFound) {
			return codeWrong, nil
		}
		return codeOfApp, err
	}
	hash, ok := recoveryCodeHash(typed)
	if !ok || !recovery {
		return codeWrong, nil
	}
	used, err := s.TwoStep.UseRecoveryCode(ctx, memberID, hash)
	if err != nil || !used {
		return codeWrong, err
	}
	return codeOfRecovery, nil
}

// countWrongCode counts a wrong code of the member's app.
func (s *AccountService) countWrongCode(ctx context.Context, two store.TwoStep, now time.Time) error {
	wrong := two.WrongCodes + 1
	var until *time.Time
	if wait := codeWait(wrong); wait > 0 {
		at := now.Add(wait)
		until = &at
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "codes of an authenticator app paused",
			memberAttr(two.MemberID), observability.Millis(keyPauseMS, wait))
	}
	return s.TwoStep.SaveWrongCodes(ctx, two.MemberID, wrong, until)
}

// waitingSignIn is a sign-in that waits for a code, as CompleteSignIn found it.
type waitingSignIn struct {
	memberID  uuid.UUID
	email     string
	proofHash []byte
	// dev is the remembered device the password was given from, and counted its
	// count with this try; nil for an ordinary sign-in.
	dev     *store.Device
	counted store.Tries
}

// CompleteSignIn starts the session of a member who gave their password (SignIn,
// PasswordResetService.Reset) and now gives a code of their authenticator app or
// a recovery code. proof is the one that step gave, and the browser presents the
// cookie that came with it.
//
// ErrSecondStepOver when there is no such sign-in for this browser: unknown,
// used, run out, or ended by secondStepTries wrong codes, by a new password or
// by turning two-step sign-in off. ErrWrongCode for a code that is not right.
//
// A wrong code counts for the member (takeCode; *TooManyError while their codes
// wait), and as a wrong password too: on the remembered device the password was
// given from, which then waits as well, or under the email, its pair with the
// address, the address and the network. The pauses of these four do not hold a
// code back: a stranger who guesses passwords can cause them, and the link of a
// forgotten password has to stay the way round them. Only a right code starts a
// count again: a right password does not (SignIn), or whoever knows it could
// guess codes without end.
func (s *AccountService) CompleteSignIn(ctx context.Context, proof, code string, client Client) (SignedIn, error) {
	return s.completeSignIn(ctx, proof, code, client, nil)
}

// completeSignIn is CompleteSignIn, or with open the end of a sign-in for
// something else (signIn): its SignedIn is then empty.
func (s *AccountService) completeSignIn(ctx context.Context, proof, code string, client Client, open opener) (SignedIn, error) {
	// It acts for nobody yet, whatever session the browser still holds.
	ctx = auth.Without(ctx)
	now := s.now()
	w, err := s.findWaitingSignIn(ctx, proof, client, now)
	if err != nil {
		return SignedIn{}, err
	}
	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedIn{}, err
	}
	var (
		me     Me
		grant  deviceGrant
		taken  acceptedCode
		ended  bool
		opened bool
	)
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.Members.HoldExclusive(ctx, w.memberID); err != nil {
			return err
		}
		// Read again under the lock: another request may have used it up.
		step, err := s.TwoStep.GetSecondStep(ctx, w.proofHash, secondStepCookie(ctx))
		if err != nil {
			return err
		}
		if !s.now().Before(step.ExpiresAt) {
			return ErrSecondStepOver
		}
		if taken, err = s.takeCode(ctx, w.memberID, code, true); err != nil {
			return err
		}
		if taken == codeWrong {
			failures, err := s.TwoStep.FailSecondStep(ctx, w.proofHash)
			if err != nil {
				return err
			}
			if ended = failures >= secondStepTries; ended {
				return s.TwoStep.DeleteSecondStep(ctx, w.proofHash)
			}
			return nil
		}
		if err := s.TwoStep.DeleteSecondStep(ctx, w.proofHash); err != nil {
			return err
		}
		var known *store.Device
		if w.dev != nil {
			d, err := s.Devices.Get(ctx, w.dev.ID)
			if err != nil {
				return err
			}
			known = &d
		}
		if open != nil {
			err = open(ctx, w.memberID)
		} else {
			// Not startSession, which refuses a member who has two-step sign-in
			// on: this is the one place where their code was right.
			grant, err = s.startSessionBorn(ctx, w.memberID, tokenHash, now, now, known, true)
		}
		if err != nil {
			return err
		}
		if taken == codeOfRecovery {
			// Their open screens show how many are left.
			if err := s.Members.Advance(ctx, w.memberID, now); err != nil {
				return err
			}
		}
		me, err = s.load(ctx, w.memberID)
		opened = err == nil
		return err
	})
	switch {
	case errors.Is(err, store.ErrNotFound), errors.Is(err, ErrTwoStepOff), errors.Is(err, ErrSecondStepOver):
		s.giveBackCode(ctx, w)
		return SignedIn{}, ErrSecondStepOver
	case err != nil:
		// The code was not judged, or its session did not start.
		s.giveBackCode(ctx, w)
		return SignedIn{}, err
	}
	if w.dev == nil {
		// Counted only now that it was judged; a count that is paused already
		// stays as it is.
		if try, err := s.countTry(ctx, LimitSignIn, s.signInLimits(client, w.email), now); err == nil && opened {
			try.right(ctx)
		}
	}
	if ended {
		return SignedIn{}, ErrSecondStepOver
	}
	if !opened {
		return SignedIn{}, ErrWrongCode
	}
	log := observability.FromContext(ctx)
	if taken == codeOfRecovery {
		log.LogAttrs(ctx, slog.LevelInfo, "recovery code used", memberAttr(w.memberID))
		s.publish(ctx, events.ToMember(w.memberID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	}
	if open != nil {
		if w.dev != nil {
			// No session renewed the device, which clears its count otherwise.
			s.settleDevice(ctx, *w.dev, w.counted, true)
		}
		return SignedIn{}, nil
	}
	s.sessionStarted(ctx, w.memberID, grant)
	attrs := []slog.Attr{memberAttr(w.memberID)}
	if w.dev != nil {
		attrs = append(attrs, slog.String(observability.KeyDeviceID, grant.deviceID.String()))
	}
	log.LogAttrs(ctx, slog.LevelInfo, "member signed in", attrs...)
	return SignedIn{Me: me, Token: token}, nil
}

// findWaitingSignIn finds the sign-in that proof and the browser's cookie
// belong to, and counts a try at its code on the remembered device, if the
// password was given from one. A pair that belongs to none is counted as a wrong
// try from the network address.
func (s *AccountService) findWaitingSignIn(ctx context.Context, proof string, client Client, now time.Time) (waitingSignIn, error) {
	var w waitingSignIn
	proofHash, known := sessionTokenHash(proof)
	if cookieHash := secondStepCookie(ctx); known && cookieHash != nil {
		err := s.Tx.Do(ctx, func(ctx context.Context) error {
			step, err := s.TwoStep.GetSecondStep(ctx, proofHash, cookieHash)
			if err != nil {
				return err
			}
			if !now.Before(step.ExpiresAt) {
				return store.ErrNotFound
			}
			w.memberID, w.proofHash = step.MemberID, proofHash
			if step.DeviceID == nil {
				cred, err := s.Credentials.GetByMember(ctx, step.MemberID)
				w.email = cred.Email
				return err
			}
			dev, err := s.Devices.GetForUpdate(ctx, step.MemberID, *step.DeviceID)
			if err != nil {
				return err
			}
			w.dev = &dev
			if w.counted, err = s.countDeviceTry(ctx, dev, now); err != nil {
				return err
			}
			return s.Devices.SaveTries(ctx, dev.ID, w.counted)
		})
		if err != nil && !errors.Is(err, store.ErrNotFound) {
			return waitingSignIn{}, err
		}
		known = err == nil
	} else {
		known = false
	}
	if !known {
		if _, err := s.countTry(ctx, LimitSignIn, s.clientTryLimits(client), now); err != nil {
			return waitingSignIn{}, err
		}
		return waitingSignIn{}, ErrSecondStepOver
	}
	return w, nil
}

// giveBackCode takes back the try, on a remembered device, of a code that was
// not judged.
func (s *AccountService) giveBackCode(ctx context.Context, w waitingSignIn) {
	if w.dev != nil {
		s.settleDevice(ctx, *w.dev, w.counted, false)
	}
}

// secondStepCookie is the hash of the browser's half of the proof, or nil.
func secondStepCookie(ctx context.Context) []byte {
	hash, _ := sessionTokenHash(device.From(ctx).SecondStep)
	return hash
}
