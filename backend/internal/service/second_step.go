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
)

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
		step, ok := matchTOTP(two.Secret, code, s.now(), two.LastStep)
		if !ok {
			return codeWrong, nil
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

// waitingSignIn is a sign-in that waits for a code, as CompleteSignIn found it,
// with its try counted.
type waitingSignIn struct {
	memberID  uuid.UUID
	proofHash []byte
	// dev is the remembered device the password was given from, and counted its
	// count with this try; nil for an ordinary sign-in, whose try is try.
	dev     *store.Device
	counted store.Tries
	try     countedTry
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
// A wrong code counts as a wrong password: on the remembered device the password
// was given from, or under the email, its pair with the address, the address and
// the network (*TooManyError while one of them waits). It is counted before it
// is looked at, so codes sent together cannot exceed the ladder. Only a right
// code starts the count again: a right password does not (SignIn), or whoever
// knows the password could guess codes without end.
func (s *AccountService) CompleteSignIn(ctx context.Context, proof, code string, client Client) (SignedIn, error) {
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
		// Not startSession, which refuses a member who has two-step sign-in
		// on: this is the one place where their code was right.
		if grant, err = s.startSessionBorn(ctx, w.memberID, tokenHash, now, now, known, true); err != nil {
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
	case ended:
		return SignedIn{}, ErrSecondStepOver
	case !opened:
		return SignedIn{}, ErrWrongCode
	}
	if w.dev == nil {
		w.try.right(ctx)
	}
	s.sessionStarted(ctx, w.memberID, grant)
	log := observability.FromContext(ctx)
	if taken == codeOfRecovery {
		log.LogAttrs(ctx, slog.LevelInfo, "recovery code used", memberAttr(w.memberID))
		s.publish(ctx, events.ToMember(w.memberID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	}
	attrs := []slog.Attr{memberAttr(w.memberID)}
	if w.dev != nil {
		attrs = append(attrs, slog.String(observability.KeyDeviceID, grant.deviceID.String()))
	}
	log.LogAttrs(ctx, slog.LevelInfo, "member signed in", attrs...)
	return SignedIn{Me: me, Token: token}, nil
}

// findWaitingSignIn finds the sign-in that proof and the browser's cookie
// belong to, and counts a try at its code. A pair that belongs to none is
// counted as a wrong try from the network address.
func (s *AccountService) findWaitingSignIn(ctx context.Context, proof string, client Client, now time.Time) (waitingSignIn, error) {
	var (
		w    waitingSignIn
		cred store.Credential
	)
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
				cred, err = s.Credentials.GetByMember(ctx, step.MemberID)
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
	if w.dev == nil {
		var err error
		if w.try, err = s.countTry(ctx, LimitSignIn, s.signInLimits(client, cred.Email), now); err != nil {
			return waitingSignIn{}, err
		}
	}
	return w, nil
}

// giveBackCode takes back the try of a code that was not judged.
func (s *AccountService) giveBackCode(ctx context.Context, w waitingSignIn) {
	if w.dev != nil {
		s.settleDevice(ctx, *w.dev, w.counted, false)
		return
	}
	w.try.giveBack(ctx, triesNetwork, triesAddress, triesPair, triesEmail)
}

// secondStepCookie is the hash of the browser's half of the proof, or nil.
func secondStepCookie(ctx context.Context) []byte {
	hash, _ := sessionTokenHash(device.From(ctx).SecondStep)
	return hash
}
