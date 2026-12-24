package service

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/lookup"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Sessions (docs/product.md, "Staying signed in"; docs/tenancy.md, "How long
// a session lasts, and how many"): a session lasts SessionLifetime after its
// last use, and each use pushes the end back, but never past SessionMaxLife
// after the session started (sessions.created_at, which nothing updates). The
// end is written at most once per SessionRenewEvery, not on every request.
// Neither length is a setting.
const (
	SessionLifetime = 30 * 24 * time.Hour
	// SessionMaxLife is auth.SessionMaxLife, the one place the absolute length
	// is written: the database check that ends a request holds a session to
	// it too, and no SQL names it.
	SessionMaxLife    = auth.SessionMaxLife
	SessionRenewEvery = time.Hour
	sessionTokenBytes = 32
)

// sessionEnd is when a session that started at born and is used at now ends:
// SessionLifetime after now, or SessionMaxLife after born, whichever is
// earlier.
func sessionEnd(born, now time.Time) time.Time {
	end, last := now.Add(SessionLifetime), born.Add(SessionMaxLife)
	if last.Before(end) {
		return last
	}
	return end
}

// sessionOver tells whether a session that started at born, and ends at
// expiresAt, is over at now: unused for SessionLifetime, or older than
// SessionMaxLife, whatever expiresAt says (a row an earlier version wrote
// may carry an end past it).
func sessionOver(born, expiresAt, now time.Time) bool {
	return !now.Before(expiresAt) || !now.Before(born.Add(SessionMaxLife))
}

// SignedIn is a new session: the member, and the session's secret value,
// for the device alone (only its hash is stored).
type SignedIn struct {
	Me    Me
	Token string
}

// SignOut ends the session the request was signed in with, on this device
// only. Without one it does nothing.
func (s *AccountService) SignOut(ctx context.Context) error {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return nil
	}
	var deleted bool
	// Ending the session is this work: it is not held to the session being on.
	err := s.HouseholdTx.Do(auth.WithoutSessionGuard(ctx), func(ctx context.Context) error {
		var err error
		deleted, err = s.Sessions.End(ctx, id.SessionKey)
		return err
	})
	if err != nil {
		return err
	}
	if deleted {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member signed out",
			slog.String(observability.KeyMemberID, id.MemberID.String()))
	}
	// Even when the session was already gone: a connection still open on it
	// ends now rather than at its next check.
	s.publish(ctx, events.ToSession(id.HouseholdID, id.MemberID, id.SessionKey), events.Message{Type: events.TypeSessionEnded})
	// The device stays, signed out: the member's other windows read their devices again.
	if deleted && s.Devices != nil {
		s.publish(ctx, events.ToMember(id.HouseholdID, id.MemberID), events.Message{Type: events.TypeDevicesChanged})
	}
	return nil
}

// Authenticate is the authenticator: it turns a proof into the member it
// identifies. Only sessions exist for now. A session that is unknown,
// malformed or expired is auth.ErrNotSignedIn (an expired one is deleted).
// renewed reports that the session's end was pushed back, so the carrier
// can refresh what the device keeps. With renew false, the session is only
// checked for validity.
func (s *AccountService) Authenticate(ctx context.Context, proof auth.Proof, renew bool) (auth.Identity, bool, error) {
	if proof.Kind != auth.KindSession {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	tokenHash, ok := sessionTokenHash(proof.Value)
	if !ok {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	return s.identify(ctx, tokenHash, renew)
}

// CheckSession tells whether the session the context's member was
// identified with is still on: nil if it is, auth.ErrNotSignedIn when it was
// signed out, ran out (it is then deleted, as a request would) or no longer
// names that member. It looks the session up exactly as a request does,
// through the identity transactor, and renews it as a request does: an open
// connection is a window that someone left on, and a window left on stays
// signed in. The renewal is the request's own (identify), so it writes at
// most once per SessionRenewEvery and never past SessionMaxLife after the
// session started, and a session that is gone, over or no longer a current
// member's is refused first, as for a request.
func (s *AccountService) CheckSession(ctx context.Context) error {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return auth.ErrNotSignedIn
	}
	found, _, err := s.identify(ctx, id.SessionKey, true)
	if err != nil {
		return err
	}
	if found.MemberID != id.MemberID || found.HouseholdID != id.HouseholdID {
		return auth.ErrNotSignedIn
	}
	return nil
}

// identify finds the member behind a session's token hash, and pushes the
// session's end back when renew is set and it is due. An expired session is
// deleted.
func (s *AccountService) identify(ctx context.Context, tokenHash []byte, renew bool) (auth.Identity, bool, error) {
	now := s.now()
	var (
		session          store.Session
		ends             time.Time
		expired, renewed bool
	)
	err := s.IdentityTx.Do(lookup.WithSession(ctx, tokenHash), func(ctx context.Context) error {
		var err error
		session, err = s.Sessions.Get(ctx, tokenHash)
		if err != nil {
			return err
		}
		// Over by its use or by its age: the lookup holds a session to the
		// absolute end itself, so that one an earlier version wrote past it
		// goes at its next use.
		if sessionOver(session.CreatedAt, session.ExpiresAt, now) {
			expired = true
			_, err := s.Sessions.Delete(ctx, tokenHash)
			return err
		}
		if renew && now.Sub(session.LastUsedAt) >= SessionRenewEvery {
			renewed = true
			ends = sessionEnd(session.CreatedAt, now)
			return s.Sessions.Touch(ctx, tokenHash, now, ends, SessionMaxLife)
		}
		// What the cookie is kept for follows this: never past the
		// absolute end, which a row an earlier version wrote may exceed.
		ends = session.ExpiresAt
		if last := session.CreatedAt.Add(SessionMaxLife); last.Before(ends) {
			ends = last
		}
		return nil
	})
	if errors.Is(err, store.ErrNotFound) || expired {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	if err != nil {
		return auth.Identity{}, false, err
	}
	id := auth.Identity{MemberID: session.MemberID, HouseholdID: session.HouseholdID, SessionKey: tokenHash, SessionRemaining: ends.Sub(now)}
	// Identifying the request is what this transaction is for: the check that
	// holds the rest of the request's work to its session is not made here.
	err = s.HouseholdTx.Do(auth.WithoutSessionGuard(auth.With(ctx, id)), func(ctx context.Context) error {
		m, err := s.Members.Get(ctx, session.MemberID)
		if err != nil {
			return err
		}
		id.Language = m.Language
		id.TimeFormat = m.TimeFormat
		if renewed && s.Devices != nil {
			// The device's last use follows the session's (about once an hour).
			// A session that has none (an older version made it during a
			// rolling deploy) is given one, so that it is listed, removable
			// and counted.
			touched, err := s.Devices.TouchSession(ctx, tokenHash, now)
			if err != nil || touched {
				return err
			}
			deviceID, err := uuid.NewV7()
			if err != nil {
				return err
			}
			_, err = s.Devices.AdoptSession(ctx, tokenHash, deviceID, now)
			return err
		}
		return nil
	})
	if errors.Is(err, store.ErrNotFound) {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	if err != nil {
		return auth.Identity{}, false, err
	}
	return id, renewed, nil
}

// newSessionToken returns a new session's secret value, as the device keeps
// it, and the hash stored for it.
func newSessionToken() (string, []byte, error) {
	raw := make([]byte, sessionTokenBytes)
	if _, err := rand.Read(raw); err != nil {
		return "", nil, fmt.Errorf("session token: %w", err)
	}
	sum := sha256.Sum256(raw)
	return base64.RawURLEncoding.EncodeToString(raw), sum[:], nil
}

// sessionTokenHash returns the stored hash of a session value, or false
// when the value cannot be one.
func sessionTokenHash(token string) ([]byte, bool) {
	raw, ok := decodeSessionToken(token)
	if !ok {
		return nil, false
	}
	sum := sha256.Sum256(raw)
	return sum[:], true
}

func decodeSessionToken(token string) ([]byte, bool) {
	if len(token) != base64.RawURLEncoding.EncodedLen(sessionTokenBytes) {
		return nil, false
	}
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != sessionTokenBytes {
		return nil, false
	}
	return raw, true
}
