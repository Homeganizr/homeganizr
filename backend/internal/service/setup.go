package service

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"fmt"
	"log/slog"
	"strings"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// Why the first run is refused. The handler turns each into its answer.
var (
	ErrSetupDone      = errors.New("the server has its household: there is nothing to set up")
	ErrWrongSetupCode = errors.New("the code is not the server's setup code")
)

// keySetupCode is the log key of the setup code the server made.
const keySetupCode = "setup_code"

// Setup is the server's first run (docs/product.md, "Joining and signing
// in"): while the server has no household, whoever knows the setup code
// creates it and becomes its owner. The database holds at most one household,
// so of two setups at once one wins, and the setup never comes back.
type Setup struct {
	accounts *AccountService
	code     string
	// made: the server made the code, so its log is where the operator reads it.
	made bool
}

// NewSetup returns the first run. code is the operator's (setup.code); when
// it is empty the server makes one, which lasts until the process ends.
func NewSetup(accounts *AccountService, code string) *Setup {
	if code = strings.TrimSpace(code); code != "" {
		return &Setup{accounts: accounts, code: code}
	}
	return &Setup{accounts: accounts, code: newSetupCode(), made: true}
}

// newSetupCode is 125 random bits, in letters and digits that cannot be taken
// for one another (base32: no 0, 1, 8 or 9), in five groups of five.
func newSetupCode() string {
	text := rand.Text()
	groups := make([]string, 5)
	for i := range groups {
		groups[i] = text[5*i : 5*i+5]
	}
	return strings.Join(groups, "-")
}

// Announce tells the operator, in the log, that the server waits for its
// first run, and gives the code when the server made it. It logs nothing once
// the household exists. At Warn: the server is of no use until someone acts,
// and a log set to warnings must show the code too.
func (s *Setup) Announce(ctx context.Context) error {
	switch err := s.Waiting(ctx); {
	case errors.Is(err, ErrSetupDone):
		return nil
	case err != nil:
		return err
	}
	log := observability.FromContext(ctx)
	if !s.made {
		log.LogAttrs(ctx, slog.LevelWarn, "this server has no household yet: open the app and enter the setup code set in setup.code (HOMEGANIZR_SETUP_CODE)")
		return nil
	}
	log.LogAttrs(ctx, slog.LevelWarn, "this server has no household yet: open the app and enter this setup code", slog.String(keySetupCode, s.code))
	return nil
}

// Waiting returns nil while the server has no household, and ErrSetupDone
// once it has one.
func (s *Setup) Waiting(ctx context.Context) error {
	var exists bool
	err := s.accounts.IdentityTx.Do(ctx, func(ctx context.Context) error {
		var err error
		exists, err = s.accounts.Households.Exists(ctx)
		return err
	})
	if err == nil && exists {
		return ErrSetupDone
	}
	return err
}

// FirstRun is what setting the server up takes.
type FirstRun struct {
	Code     string
	Name     string
	Email    string
	Password string
	TimeZone string
	// Language is the owner's, and the one Home is named in.
	Language string
	// Client is the network the request comes from.
	Client Client
}

// SetUp creates the household and its owner, and signs the owner in. The code
// is judged before anything else the person typed, and the password is hashed
// only once the code is right.
func (s *Setup) SetUp(ctx context.Context, in FirstRun) (SignedIn, error) {
	if err := s.Waiting(ctx); err != nil {
		return SignedIn{}, err
	}
	if err := s.checkCode(ctx, in.Code, in.Client); err != nil {
		return SignedIn{}, err
	}
	a := s.accounts
	owner := newOwner{language: supportedLanguage(in.Language), timeZone: in.TimeZone}
	var err error
	if owner.name, err = cleanPersonName(in.Name); err != nil {
		return SignedIn{}, err
	}
	if owner.email, err = StoredEmail(in.Email); err != nil {
		return SignedIn{}, err
	}
	if err := checkNewPassword(in.Password); err != nil {
		return SignedIn{}, err
	}
	if !ValidTimeZone(in.TimeZone) {
		return SignedIn{}, ErrInvalidTimeZone
	}
	release, err := a.admit(ctx, LimitSetup, in.Client.Address)
	if err != nil {
		return SignedIn{}, err
	}
	owner.passwordHash, err = a.Passwords.Hash(ctx, in.Password)
	release()
	if err != nil {
		return SignedIn{}, err
	}
	out, err := a.createHousehold(ctx, owner)
	if errors.Is(err, store.ErrHouseholdExists) {
		return SignedIn{}, ErrSetupDone
	}
	return out, err
}

// errRightCode ends the counting transaction of a right code, rolled back: it
// is not a wrong try, so nothing of it stays.
var errRightCode = errors.New("the setup code is right")

// checkCode compares code with the server's. Tries are counted like a
// sign-in's, on the same counters of the network address and its IPv6 /48
// (throttle.go), and before the comparison, so that tries sent together
// cannot exceed the limit.
func (s *Setup) checkCode(ctx context.Context, code string, client Client) error {
	a := s.accounts
	now := a.now()
	keys := a.clientKeys(client)
	full, err := a.roomForThrottles(ctx, keys, now)
	if err != nil {
		return err
	}
	err = a.IdentityTx.Do(ctx, func(ctx context.Context) error {
		if _, _, err := a.countTries(ctx, keys, now, full, false); err != nil {
			return err
		}
		if sameCode(code, s.code) {
			return errRightCode
		}
		return nil
	})
	var paused *pausedError
	switch {
	case errors.Is(err, errRightCode):
		return nil
	case errors.As(err, &paused):
		return &TooManyError{Limit: LimitSetup, RetryAfter: paused.wait}
	case errors.Is(err, errCountersFull):
		return &TooManyError{Limit: LimitSetup, RetryAfter: a.ceiling.retryAfter(now)}
	case err != nil:
		return err
	}
	return ErrWrongSetupCode
}

// sameCode compares two codes, spaces around them aside, in a time that says
// nothing about where they differ or how long they are.
func sameCode(given, want string) bool {
	g, w := sha256.Sum256([]byte(strings.TrimSpace(given))), sha256.Sum256([]byte(want))
	return subtle.ConstantTimeCompare(g[:], w[:]) == 1
}

// newOwner is the household's first member, checked: their name and email in
// their stored forms, and the household's time zone.
type newOwner struct {
	name, email, passwordHash, language, timeZone string
}

// createHousehold creates the household with its owner and its Home, and
// starts the owner's session, in one transaction. store.ErrHouseholdExists
// when the server has its household already.
func (s *AccountService) createHousehold(ctx context.Context, owner newOwner) (SignedIn, error) {
	now := s.now()
	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedIn{}, err
	}
	householdID, err := uuid.NewV7()
	if err != nil {
		return SignedIn{}, fmt.Errorf("household id: %w", err)
	}
	memberID, err := uuid.NewV7()
	if err != nil {
		return SignedIn{}, fmt.Errorf("member id: %w", err)
	}
	homeID, err := uuid.NewV7()
	if err != nil {
		return SignedIn{}, fmt.Errorf("home id: %w", err)
	}
	homeName, homeNameKey, err := newHomeName(owner.language)
	if err != nil {
		return SignedIn{}, fmt.Errorf("home name: %w", err)
	}
	var (
		me    Me
		grant deviceGrant
	)
	err = s.HouseholdTx.Do(tenant.With(ctx, householdID), func(ctx context.Context) error {
		h, err := s.Households.Create(ctx, owner.timeZone, now)
		if err != nil {
			return err
		}
		m, err := s.Members.Create(ctx, store.NewMember{
			ID: memberID, Name: owner.name, Colour: MemberColours[0], Language: owner.language, Owner: true, CreatedAt: now,
		})
		if err != nil {
			return err
		}
		// The household has its Home from the start: the top of its places.
		if _, err := s.Places.CreateHome(ctx, homeID, homeName, homeNameKey, now); err != nil {
			return err
		}
		if err := s.Credentials.Create(ctx, store.Credential{MemberID: memberID, Email: owner.email, PasswordHash: owner.passwordHash}, now); err != nil {
			return err
		}
		if grant, err = s.startSession(ctx, memberID, tokenHash, now, nil); err != nil {
			return err
		}
		me = Me{Member: m, Email: owner.email, Household: h}
		return nil
	})
	if err != nil {
		return SignedIn{}, err
	}
	s.sessionStarted(ctx, householdID, memberID, grant)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "household created",
		slog.String(observability.KeyHouseholdID, householdID.String()), slog.String(observability.KeyMemberID, memberID.String()))
	return SignedIn{Me: me, Token: token}, nil
}
