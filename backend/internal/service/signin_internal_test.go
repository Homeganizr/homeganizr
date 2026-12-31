package service

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// signInMember is the one member the fakes know, with their password's hash.
type signInMember struct {
	hash string
	// members, when set, is the emails that have an account; any other is
	// unknown. Unset, every email is the member's.
	members map[string]bool
	// Each step of the transaction that signs in, in order; nil succeeds.
	hold, holdVerifier, createSession, load func(ctx context.Context) error
	sessions                                int
}

var signInMemberID = uuid.MustParse("01930000-0000-7000-8000-000000000012")

func (f *signInMember) credential() store.Credential {
	return store.Credential{MemberID: signInMemberID, Email: "ada@example.com", PasswordHash: f.hash}
}

func step(ctx context.Context, fn func(context.Context) error) error {
	if fn == nil {
		return nil
	}
	return fn(ctx)
}

type signInCredentials struct {
	store.CredentialRepository
	f *signInMember
}

func (c signInCredentials) FindByEmail(_ context.Context, email string) (store.Credential, error) {
	if c.f.members != nil && !c.f.members[email] {
		return store.Credential{}, store.ErrNotFound
	}
	return c.f.credential(), nil
}

func (c signInCredentials) GetByMember(context.Context, uuid.UUID) (store.Credential, error) {
	return c.f.credential(), nil
}

func (c signInCredentials) HoldVerifier(ctx context.Context, _ uuid.UUID, _ string) error {
	return step(ctx, c.f.holdVerifier)
}

type signInMembers struct {
	store.MemberRepository
	f *signInMember
}

func (m signInMembers) HoldExclusive(ctx context.Context, _ uuid.UUID) error {
	return step(ctx, m.f.hold)
}

func (m signInMembers) Get(ctx context.Context, _ uuid.UUID) (store.Member, error) {
	return store.Member{ID: signInMemberID}, step(ctx, m.f.load)
}

func (m signInMembers) GetWithHousehold(ctx context.Context, _ uuid.UUID) (store.Member, store.Household, error) {
	return store.Member{ID: signInMemberID}, store.Household{}, step(ctx, m.f.load)
}

type signInSessions struct {
	store.SessionRepository
	f *signInMember
}

func (s signInSessions) Get(context.Context, []byte) (store.Session, error) {
	return store.Session{MemberID: signInMemberID}, nil
}

func (s signInSessions) Create(ctx context.Context, _ store.Session) error {
	if err := step(ctx, s.f.createSession); err != nil {
		return err
	}
	s.f.sessions++
	return nil
}

type signInHouseholds struct{ store.HouseholdRepository }

func (signInHouseholds) Get(context.Context) (store.Household, error) {
	return store.Household{}, nil
}

// A try is given back whenever the sign-in did not fail on the password: a
// failure of the database or a client gone before commit says nothing against
// it, and pauses no one. Only a try refused as for a wrong password (the
// member removed, or the password changed since it was checked) stays counted.
func TestASignInWithTheRightPasswordIsCountedOnlyWhenRefused(t *testing.T) {
	removed := func(context.Context) error { return store.ErrNotFound }
	databaseGone := func(context.Context) error { return errors.New("database gone") }
	for name, c := range map[string]struct {
		set func(f *signInMember, cancel context.CancelFunc)
		// committed is whether the sign-in succeeds; counted, whether the
		// try stays counted.
		committed, counted bool
		err                error
	}{
		"the client goes away once committed": {
			set: func(f *signInMember, cancel context.CancelFunc) {
				f.load = func(context.Context) error { cancel(); return nil }
			},
			committed: true,
		},
		"the member was removed meanwhile": {
			set:     func(f *signInMember, _ context.CancelFunc) { f.hold = removed },
			counted: true, err: ErrInvalidCredentials,
		},
		"the password was changed meanwhile": {
			set:     func(f *signInMember, _ context.CancelFunc) { f.holdVerifier = removed },
			counted: true, err: ErrInvalidCredentials,
		},
		"the session cannot be made": {
			set: func(f *signInMember, _ context.CancelFunc) { f.createSession = databaseGone },
		},
		"the member cannot be read": {
			set: func(f *signInMember, _ context.CancelFunc) { f.load = databaseGone },
		},
		"the client goes away before commit": {
			set: func(f *signInMember, cancel context.CancelFunc) {
				f.createSession = func(ctx context.Context) error { cancel(); return ctx.Err() }
			},
			err: context.Canceled,
		},
	} {
		t.Run(name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			passwords, err := NewPasswords(t.Context(), cheap)
			require.NoError(t, err)
			hash, err := passwords.Hash(t.Context(), "correct horse")
			require.NoError(t, err)
			f := &signInMember{hash: hash}
			c.set(f, cancel)
			s := NewAccountService(AccountDeps{
				TwoStep:    noTwoStep{},
				Households: signInHouseholds{}, Members: signInMembers{f: f}, Credentials: signInCredentials{f: f}, Sessions: signInSessions{f: f},
				Devices: &memDevices{}, Tx: direct{}, Passwords: passwords, Now: time.Now,
			}, AccountConfig{EmailLimit: 10, EmailWindow: time.Hour})

			got, err := s.SignIn(ctx, "ada@example.com", "correct horse", Client{Address: "192.0.2.1"})

			if c.committed {
				require.NoError(t, err)
				assert.NotEmpty(t, got.Token, "the cookie is set")
				assert.Equal(t, 1, f.sessions)
			} else {
				require.Error(t, err)
				if c.err != nil {
					require.ErrorIs(t, err, c.err)
				}
			}
			want := 0
			if c.counted {
				want = 1
			}
			for _, key := range []triesKey{{triesAddress, "192.0.2.1"}, {triesPair, "ada@example.com\x00192.0.2.1"}, {triesEmail, "ada@example.com"}} {
				assert.Equal(t, want, s.tries.get(key).Failures, key.by)
			}
		})
	}
}

// A sign-in that fails in the database before its password is checked gives its
// try back everywhere.
func TestASignInThatCannotLookTheEmailUpCountsNothing(t *testing.T) {
	down := errors.New("database down")
	s := NewAccountService(AccountDeps{
		TwoStep: noTwoStep{},
		Tx:      txFunc(func(context.Context, func(context.Context) error) error { return down }), Now: time.Now,
	}, AccountConfig{EmailLimit: 10, EmailWindow: time.Hour})
	_, err := s.SignIn(t.Context(), "ada@example.com", "correct horse", Client{Address: "192.0.2.1"})
	require.ErrorIs(t, err, down)
	assert.Empty(t, s.tries.counts.counters)
	assert.Zero(t, s.tries.get(triesKey{triesEmail, "ada@example.com"}))
}

// txFunc is a transaction made of one function.
type txFunc func(context.Context, func(context.Context) error) error

func (f txFunc) Do(ctx context.Context, fn func(context.Context) error) error { return f(ctx, fn) }

func (f txFunc) DoSnapshot(ctx context.Context, fn func(context.Context) error) error {
	return f(ctx, fn)
}

// oneReadSessions answers only GetWithMember: any other call of the embedded
// nil repository panics, as does any call of a repository that is not set.
type oneReadSessions struct {
	store.SessionRepository
	reads int
	found store.IdentifiedSession
}

func (s *oneReadSessions) GetWithMember(context.Context, []byte) (store.IdentifiedSession, error) {
	s.reads++
	return s.found, nil
}

// Identifying a session that needs no renewal is one read, the session with
// its member; a session with no current member identifies nobody.
func TestIdentifyingASessionReadsOnce(t *testing.T) {
	now := time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)
	member := uuid.New()
	sessions := &oneReadSessions{found: store.IdentifiedSession{
		Session: store.Session{MemberID: member, CreatedAt: now, LastUsedAt: now, ExpiresAt: now.Add(time.Hour)},
		Member:  &store.SessionMember{Language: "fr", TimeFormat: "h12"},
	}}
	s := NewAccountService(AccountDeps{TwoStep: noTwoStep{}, Sessions: sessions, Tx: direct{}, Now: func() time.Time { return now }}, AccountConfig{})

	id, renewed, err := s.identify(t.Context(), []byte("hash"), true)
	require.NoError(t, err)
	assert.False(t, renewed)
	assert.Equal(t, member, id.MemberID)
	assert.Equal(t, "fr", id.Language)
	assert.Equal(t, "h12", id.TimeFormat)
	assert.Equal(t, 1, sessions.reads)

	sessions.found.Member = nil
	_, _, err = s.identify(t.Context(), []byte("hash"), true)
	assert.ErrorIs(t, err, auth.ErrNotSignedIn)
}
