package service

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a server does not start on the database it was given.
var (
	// ErrDemoOverRealHousehold: demo.mode is set, and the household is not one
	// that a demo created. A reset would erase it.
	ErrDemoOverRealHousehold = errors.New("demo.mode (HOMEGANIZR_DEMO_MODE) is set, but this database holds a household that is not a demo: a demo erases its household at every reset, so the server does not start; leave demo.mode empty, or give the demo a new, empty database")
	// ErrRealOverDemoHousehold: demo.mode is empty, and the household is a
	// demo's. Its sign-in may have been shown to everybody.
	ErrRealOverDemoHousehold = errors.New("this database holds the household of a demo, whose sign-in may be known to anyone, and demo.mode (HOMEGANIZR_DEMO_MODE) is empty: the server does not start; set demo.mode again, or start with a new, empty database")
)

const (
	// demoCheckEvery is how often at least a server looks whether a reset is
	// due: another server may have done the last one.
	demoCheckEvery = time.Minute
	// demoRetryWait is the wait before a reset that failed is tried again, and
	// demoStartTries how many times the one at start-up is.
	demoRetryWait  = time.Second
	demoStartTries = 20
)

// keyDemoResetsAt is the log key of when a demo is next reset.
const keyDemoResetsAt = "resets_at"

// DemoState is what the server tells about itself when it is a demo.
type DemoState struct {
	Public bool
	// ResetsAt is when the household goes back to how it began.
	ResetsAt time.Time
	// SignIn is what a public demo shows to every visitor; nil for a demo that
	// is not public.
	SignIn *DemoSignIn
}

// DemoSignIn is an email and the password that goes with it.
type DemoSignIn struct{ Email, Password string }

// DemoConfig is what the operator decides. The settings are checked when they
// are read, but for the form of the emails.
type DemoConfig struct {
	Public                            bool
	ResetInterval                     time.Duration
	OwnerEmail, MemberEmail, Password string
}

// DemoDeps are what a demo writes its household with.
type DemoDeps struct {
	Demo        store.DemoRepository
	Members     store.MemberRepository
	Credentials store.CredentialRepository
	Places      store.PlaceRepository
	Items       store.ItemRepository
	Tasks       store.TaskRepository
	Occurrences store.OccurrenceRepository
	Tx          Transactor
	Passwords   *Passwords
	Events      events.Publisher
	Now         func() time.Time
}

// Demo keeps the household of a demo server: it fills an empty database, and
// puts the household back to how it began at each start and then at each
// interval. No request reaches it.
type Demo struct {
	DemoDeps
	cfg    DemoConfig
	people []demoPerson
}

// NewDemo returns the demo. It hashes the passwords once, for every reset.
func NewDemo(ctx context.Context, deps DemoDeps, cfg DemoConfig) (*Demo, error) {
	var err error
	if cfg.OwnerEmail, err = StoredEmail(cfg.OwnerEmail); err != nil {
		return nil, fmt.Errorf("demo.owner-email (HOMEGANIZR_DEMO_OWNER_EMAIL): %w", err)
	}
	if cfg.MemberEmail, err = StoredEmail(cfg.MemberEmail); err != nil {
		return nil, fmt.Errorf("demo.member-email (HOMEGANIZR_DEMO_MEMBER_EMAIL): %w", err)
	}
	if cfg.OwnerEmail == cfg.MemberEmail {
		return nil, errors.New("demo.member-email (HOMEGANIZR_DEMO_MEMBER_EMAIL) must be another address than demo.owner-email")
	}
	known, err := deps.Passwords.Hash(ctx, cfg.Password)
	if err != nil {
		return nil, err
	}
	// Nobody signs in as the third person: their password is thrown away.
	unknown, err := deps.Passwords.Hash(ctx, rand.Text())
	if err != nil {
		return nil, err
	}
	return &Demo{DemoDeps: deps, cfg: cfg, people: []demoPerson{
		{name: "Robin", email: cfg.OwnerEmail, passwordHash: known},
		{name: "Alex", email: cfg.MemberEmail, passwordHash: known},
		{name: "Charlie", email: "charlie@demo.invalid", passwordHash: unknown},
	}}, nil
}

// CheckNoDemo refuses a normal server on the database of a demo
// (ErrRealOverDemoHousehold).
func CheckNoDemo(ctx context.Context, tx Transactor, demo store.DemoRepository) error {
	err := tx.Do(ctx, func(ctx context.Context) error {
		_, err := demo.SeededAt(ctx)
		return err
	})
	switch {
	case errors.Is(err, store.ErrNotFound), errors.Is(err, store.ErrNotDemo):
		return nil
	case err != nil:
		return fmt.Errorf("look for a demo household: %w", err)
	}
	return ErrRealOverDemoHousehold
}

// State tells when the next reset is.
func (d *Demo) State(ctx context.Context) (DemoState, error) {
	var seeded time.Time
	err := d.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		seeded, err = d.Demo.SeededAt(ctx)
		return err
	})
	if err != nil {
		return DemoState{}, err
	}
	st := DemoState{Public: d.cfg.Public, ResetsAt: seeded.Add(d.cfg.ResetInterval).UTC()}
	if st.Public {
		st.SignIn = &DemoSignIn{Email: d.cfg.OwnerEmail, Password: d.cfg.Password}
	}
	return st, nil
}

// Start resets the household, before the server serves anything. A household
// that another server keeps busy is tried again for a while.
func (d *Demo) Start(ctx context.Context) error {
	for try := 1; ; try++ {
		_, err := d.reset(ctx, true)
		if !errors.Is(err, store.ErrDemoBusy) || try == demoStartTries {
			return err
		}
		if !sleep(ctx, demoRetryWait) {
			return ctx.Err()
		}
	}
}

// ResetIfDue resets the household when its time has come, and returns when to
// look again.
func (d *Demo) ResetIfDue(ctx context.Context) (time.Time, error) { return d.reset(ctx, false) }

// Run resets the household each time it is due, until ctx is cancelled. A
// reset that fails is logged, and tried again shortly after.
func (d *Demo) Run(ctx context.Context) {
	for {
		wait := demoRetryWait
		// A panic ends this turn alone.
		observability.Guard(ctx, func() {
			next, err := d.ResetIfDue(ctx)
			switch {
			case ctx.Err() != nil:
			case errors.Is(err, store.ErrDemoBusy):
				observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "the demo is in use: its reset is tried again")
			case err != nil:
				wait = demoCheckEvery
				observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "resetting the demo failed", observability.Err(err))
			default:
				wait = min(max(next.Sub(d.Now()), demoRetryWait), demoCheckEvery)
			}
		})
		if !sleep(ctx, wait) {
			return
		}
	}
}

// sleep waits for wait; false when ctx ended first.
func sleep(ctx context.Context, wait time.Duration) bool {
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}

// reset erases the household and writes it again, in one transaction: every
// request sees the one before or the one after. The new rows have new ids, so
// a request that was on its way finds its session, and what it was about,
// gone. Servers that share the database take turns, and the second finds that
// nothing is due any more. It returns when the next reset is due.
func (d *Demo) reset(ctx context.Context, always bool) (time.Time, error) {
	var (
		next time.Time
		left []store.Member
		done bool
	)
	err := d.Tx.Do(ctx, func(ctx context.Context) error {
		if err := d.Demo.Lock(ctx); err != nil {
			return err
		}
		now := d.Now().Truncate(time.Microsecond)
		seeded, err := d.Demo.SeededAt(ctx)
		if err != nil && !errors.Is(err, store.ErrNotFound) {
			return err
		}
		if next = seeded.Add(d.cfg.ResetInterval).UTC(); err == nil && !always && now.Before(next) {
			return nil
		}
		if left, err = d.Members.List(ctx); err != nil {
			return err
		}
		if err := d.Demo.Erase(ctx); err != nil {
			return err
		}
		if err := d.seed(ctx, now); err != nil {
			return err
		}
		next, done = now.Add(d.cfg.ResetInterval).UTC(), true
		return nil
	})
	if errors.Is(err, store.ErrNotDemo) || errors.Is(err, store.ErrHouseholdExists) {
		return time.Time{}, ErrDemoOverRealHousehold
	}
	if err != nil {
		return time.Time{}, err
	}
	if done {
		// The windows of those who were signed in go to sign-in. Those of
		// another server do at the next check of their session.
		for _, m := range left {
			d.Events.Publish(ctx, events.ToMember(m.ID), events.Message{Type: events.TypeSessionEnded})
		}
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "the demo is as it began", slog.Time(keyDemoResetsAt, next))
	}
	return next, nil
}

// demoPerson is a member of the demo's household.
type demoPerson struct {
	id                        uuid.UUID
	name, email, passwordHash string
}
