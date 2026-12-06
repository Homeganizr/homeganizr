package service

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"regexp"
	"strings"
	"sync/atomic"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// Transactor runs fn in one database transaction: the household transactor
// (scoped to the context's tenant) or the identity transactor.
type Transactor interface {
	Do(ctx context.Context, fn func(ctx context.Context) error) error
}

// Why a request about an account is refused. The handler turns each into
// its answer; none of them is a failure of the server.
var (
	ErrCreationClosed     = errors.New("household creation is closed on this deployment")
	ErrInvalidName        = errors.New("the name is empty once trimmed, or longer than 80 characters")
	ErrInvalidEmail       = errors.New("the email is not an email address")
	ErrPasswordTooShort   = errors.New("the password is shorter than 10 characters")
	ErrPasswordTooLong    = errors.New("the password is longer than 256 characters")
	ErrInvalidTimeZone    = errors.New("the time zone is not one the server can load")
	ErrEmailInUse         = errors.New("the email already belongs to a member")
	ErrInvalidCredentials = errors.New("the email and password do not go together")
)

// Which limit refused a request (TooManyError.Limit).
const (
	LimitSignIn           = "sign_in"           // too many wrong sign-in tries
	LimitHouseholdCreated = "household_created" // too many households created from one address
	LimitPreview          = "preview"           // too many schedule previews from one member
)

// TooManyError refuses a request for a while: too many tries or requests.
type TooManyError struct {
	Limit      string
	RetryAfter time.Duration
}

func (e *TooManyError) Error() string { return "refused for a while: too many requests" }

// The rules for names and passwords (docs/product.md, "Joining and signing
// in"), counted in characters, not bytes.
const (
	maxNameChars     = 80
	minPasswordChars = 10
	maxPasswordChars = 256
	maxEmailChars    = 254
)

// Sessions (docs/product.md, "Staying signed in"): a session lasts
// SessionLifetime after its last use, and each use pushes the end back. The
// end is written at most once per SessionRenewEvery, not on every request.
const (
	SessionLifetime   = 30 * 24 * time.Hour
	SessionRenewEvery = time.Hour
	sessionTokenBytes = 32
)

// MemberColours are the colour markers, in the order they are handed out.
var MemberColours = []string{"magenta", "yellow", "lime", "violet", "sky"}

// Languages are the languages a member can choose; the first is the default.
var Languages = []string{"en", "fr", "es"}

// sweepEvery is how many sign-ins and creations go by between two sweeps of
// expired sessions and stale counters.
const sweepEvery = 256

// staleAfter is how long a counter is kept after its last use.
const staleAfter = 24 * time.Hour

// Log keys of the account lines.
const (
	keyLimit   = "limit"
	keyPauseMS = "pause_ms"
	keySwept   = "swept"
)

// AccountConfig is what the operator decides.
type AccountConfig struct {
	// CreationOpen lets anyone who reaches the app create a household.
	CreationOpen bool
	// CreationLimit households may be created from one network address per
	// CreationWindow.
	CreationLimit  int
	CreationWindow time.Duration
}

// AccountDeps are the account service's collaborators.
type AccountDeps struct {
	Households  repository.HouseholdRepository
	Members     repository.MemberRepository
	Credentials repository.CredentialRepository
	Sessions    repository.SessionRepository
	Throttles   repository.ThrottleRepository
	RateLimits  repository.RateLimitRepository
	// HouseholdTx scopes household work to the context's tenant; IdentityTx
	// runs the lookups made before a household is known.
	HouseholdTx Transactor
	IdentityTx  Transactor
	Passwords   *Passwords
	Now         func() time.Time
}

// AccountService creates households, signs members in and out, and tells
// who a session belongs to.
type AccountService struct {
	AccountDeps
	cfg   AccountConfig
	calls atomic.Uint64
}

// NewAccountService returns the service.
func NewAccountService(deps AccountDeps, cfg AccountConfig) *AccountService {
	return &AccountService{AccountDeps: deps, cfg: cfg}
}

// Me is a member, their sign-in email and their household.
type Me struct {
	Member    repository.Member
	Email     string
	Household repository.Household
}

// SignedIn is a new session: the member, and the session's secret value,
// for the device alone (only its hash is stored).
type SignedIn struct {
	Me    Me
	Token string
}

// NewHousehold is what creating a household takes.
type NewHousehold struct {
	Name     string
	Email    string
	Password string
	TimeZone string
	// Language is the request's language, which becomes the member's.
	Language string
	// ClientKey is the network address the request came from, in the form
	// limits are kept by (clientaddr.Key).
	ClientKey string
}

// CreationOpen reports whether anyone may create a household here.
func (s *AccountService) CreationOpen() bool { return s.cfg.CreationOpen }

// NormalizeEmail is the form an email is stored and compared in: trimmed and
// lower-cased.
func NormalizeEmail(email string) string { return strings.ToLower(strings.TrimSpace(email)) }

// CreateHousehold creates a household, its first member (the owner, with the
// first colour marker and the request's language) and that member's
// credentials, and signs them in, all in one transaction.
func (s *AccountService) CreateHousehold(ctx context.Context, in NewHousehold) (SignedIn, error) {
	if !s.cfg.CreationOpen {
		return SignedIn{}, ErrCreationClosed
	}
	name := strings.TrimSpace(in.Name)
	if n := utf8.RuneCountInString(name); n < 1 || n > maxNameChars {
		return SignedIn{}, ErrInvalidName
	}
	email := NormalizeEmail(in.Email)
	if !plausibleEmail(email) {
		return SignedIn{}, ErrInvalidEmail
	}
	switch n := utf8.RuneCountInString(in.Password); {
	case n < minPasswordChars:
		return SignedIn{}, ErrPasswordTooShort
	case n > maxPasswordChars:
		return SignedIn{}, ErrPasswordTooLong
	}
	if !ValidTimeZone(in.TimeZone) {
		return SignedIn{}, ErrInvalidTimeZone
	}
	language := supportedLanguage(in.Language)
	now := s.Now()
	defer s.maybeSweep(ctx)

	// Counted before anything is looked up, so the limit also bounds how
	// fast "email in use" can be asked.
	// The hit is committed whatever the answer (the closure returns nil for
	// a refusal), so a refused try counts too.
	var (
		retry time.Duration
		inUse bool
	)
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		w, err := s.RateLimits.Hit(ctx, rateLimitKey(LimitHouseholdCreated, in.ClientKey), now, s.cfg.CreationWindow)
		if err != nil {
			return err
		}
		if w.Hits > s.cfg.CreationLimit {
			retry = max(w.Start.Add(s.cfg.CreationWindow).Sub(now), time.Second)
			return nil
		}
		_, err = s.Credentials.FindByEmail(ctx, email)
		switch {
		case err == nil:
			inUse = true
		case !errors.Is(err, repository.ErrNotFound):
			return err
		}
		return nil
	})
	switch {
	case err != nil:
		return SignedIn{}, err
	case retry > 0:
		return SignedIn{}, &TooManyError{Limit: LimitHouseholdCreated, RetryAfter: retry}
	case inUse:
		return SignedIn{}, ErrEmailInUse
	}

	hash, err := s.Passwords.Hash(ctx, in.Password)
	if err != nil {
		return SignedIn{}, err
	}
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
	var me Me
	err = s.HouseholdTx.Do(tenant.With(ctx, householdID), func(ctx context.Context) error {
		h, err := s.Households.Create(ctx, in.TimeZone, now)
		if err != nil {
			return err
		}
		m, err := s.Members.Create(ctx, repository.NewMember{
			ID: memberID, Name: name, Colour: MemberColours[0], Language: language, Owner: true, CreatedAt: now,
		})
		if err != nil {
			return err
		}
		err = s.Credentials.Create(ctx, repository.Credential{MemberID: memberID, HouseholdID: householdID, Email: email, PasswordHash: hash}, now)
		if errors.Is(err, repository.ErrEmailInUse) {
			// Taken since the check above, by a request running alongside.
			return ErrEmailInUse
		}
		if err != nil {
			return err
		}
		if err := s.Sessions.Create(ctx, repository.Session{
			TokenHash: tokenHash, MemberID: memberID, HouseholdID: householdID, CreatedAt: now, LastUsedAt: now, ExpiresAt: now.Add(SessionLifetime),
		}); err != nil {
			return err
		}
		me = Me{Member: m, Email: email, Household: h}
		return nil
	})
	if err != nil {
		return SignedIn{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "household created",
		slog.String(observability.KeyHouseholdID, householdID.String()), slog.String(observability.KeyMemberID, memberID.String()))
	return SignedIn{Me: me, Token: token}, nil
}

// SignIn signs a member in with their email and password, and starts a new
// session. A wrong password and an unknown email take the same time and get
// the same ErrInvalidCredentials. Too many wrong tries for the email, or
// from the network address, get a *TooManyError until the pause is over,
// without the password being checked.
func (s *AccountService) SignIn(ctx context.Context, email, password, clientKey string) (SignedIn, error) {
	email = NormalizeEmail(email)
	now := s.Now()
	emailKey, addressKey := throttleKey("email", email), throttleKey("address", clientKey)
	defer s.maybeSweep(ctx)

	var (
		cred  repository.Credential
		found bool
		retry time.Duration
	)
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		byEmail, err := s.Throttles.Lock(ctx, emailKey)
		if err != nil {
			return err
		}
		byAddress, err := s.Throttles.Lock(ctx, addressKey)
		if err != nil {
			return err
		}
		if retry = max(pausedFor(byEmail, now), pausedFor(byAddress, now)); retry > 0 {
			return nil
		}
		byEmail = s.countTry(ctx, byEmail, now, EmailThreshold, "email")
		byAddress = s.countTry(ctx, byAddress, now, AddressThreshold, "address")
		if err := s.Throttles.Save(ctx, byEmail, now); err != nil {
			return err
		}
		if err := s.Throttles.Save(ctx, byAddress, now); err != nil {
			return err
		}
		cred, err = s.Credentials.FindByEmail(ctx, email)
		switch {
		case err == nil:
			found = true
		case !errors.Is(err, repository.ErrNotFound):
			return err
		}
		return nil
	})
	if err != nil {
		return SignedIn{}, err
	}
	if retry > 0 {
		return SignedIn{}, &TooManyError{Limit: LimitSignIn, RetryAfter: retry}
	}

	// The password is checked outside any transaction: hashing is slow, and
	// must not hold a connection or a lock.
	if !found {
		if err := s.Passwords.VerifyNobody(ctx, password); err != nil {
			return SignedIn{}, err
		}
		return SignedIn{}, ErrInvalidCredentials
	}
	ok, err := s.Passwords.Verify(ctx, password, cred.PasswordHash)
	if err != nil {
		return SignedIn{}, err
	}
	if !ok {
		return SignedIn{}, ErrInvalidCredentials
	}

	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedIn{}, err
	}
	err = s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		byEmail, err := s.Throttles.Lock(ctx, emailKey)
		if err != nil {
			return err
		}
		if err := s.Throttles.Save(ctx, forgetTries(byEmail), now); err != nil {
			return err
		}
		byAddress, err := s.Throttles.Lock(ctx, addressKey)
		if err != nil {
			return err
		}
		if err := s.Throttles.Save(ctx, forgiveTry(byAddress), now); err != nil {
			return err
		}
		return s.Sessions.Create(ctx, repository.Session{
			TokenHash: tokenHash, MemberID: cred.MemberID, HouseholdID: cred.HouseholdID,
			CreatedAt: now, LastUsedAt: now, ExpiresAt: now.Add(SessionLifetime),
		})
	})
	if err != nil {
		return SignedIn{}, err
	}
	ctx = auth.With(ctx, auth.Identity{MemberID: cred.MemberID, HouseholdID: cred.HouseholdID, SessionKey: tokenHash})
	me, err := s.Me(ctx)
	if err != nil {
		return SignedIn{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member signed in",
		slog.String(observability.KeyHouseholdID, cred.HouseholdID.String()), slog.String(observability.KeyMemberID, cred.MemberID.String()))
	return SignedIn{Me: me, Token: token}, nil
}

// countTry counts a try, and logs a Warn when it starts a pause.
func (s *AccountService) countTry(ctx context.Context, t repository.Throttle, now time.Time, threshold int, limit string) repository.Throttle {
	t = countTry(t, now, threshold)
	if d := pausedFor(t, now); d > 0 {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "sign-in tries paused",
			slog.String(keyLimit, limit), observability.Millis(keyPauseMS, d))
	}
	return t
}

// SignOut ends the session the request was signed in with, on this device
// only. Without one it does nothing.
func (s *AccountService) SignOut(ctx context.Context) error {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return nil
	}
	var deleted bool
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		var err error
		deleted, err = s.Sessions.Delete(ctx, id.SessionKey)
		return err
	})
	if err != nil {
		return err
	}
	if deleted {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member signed out",
			slog.String(observability.KeyMemberID, id.MemberID.String()))
	}
	return nil
}

// Authenticate is the authenticator: it turns a proof into the member it
// identifies. Only sessions exist for now. A session that is unknown,
// malformed or expired is auth.ErrNotSignedIn (an expired one is deleted).
// renewed reports that the session's end was pushed back, so the carrier
// can refresh what the device keeps.
func (s *AccountService) Authenticate(ctx context.Context, proof auth.Proof) (auth.Identity, bool, error) {
	if proof.Kind != auth.KindSession {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	tokenHash, ok := sessionTokenHash(proof.Value)
	if !ok {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	now := s.Now()
	var (
		session          repository.Session
		expired, renewed bool
	)
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		var err error
		session, err = s.Sessions.Get(ctx, tokenHash)
		if err != nil {
			return err
		}
		if !now.Before(session.ExpiresAt) {
			expired = true
			_, err := s.Sessions.Delete(ctx, tokenHash)
			return err
		}
		if now.Sub(session.LastUsedAt) >= SessionRenewEvery {
			renewed = true
			return s.Sessions.Touch(ctx, tokenHash, now, now.Add(SessionLifetime))
		}
		return nil
	})
	if errors.Is(err, repository.ErrNotFound) || expired {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	if err != nil {
		return auth.Identity{}, false, err
	}
	id := auth.Identity{MemberID: session.MemberID, HouseholdID: session.HouseholdID, SessionKey: tokenHash}
	err = s.HouseholdTx.Do(auth.With(ctx, id), func(ctx context.Context) error {
		m, err := s.Members.Get(ctx, session.MemberID)
		if err != nil {
			return err
		}
		id.Language = m.Language
		return nil
	})
	if errors.Is(err, repository.ErrNotFound) {
		return auth.Identity{}, false, auth.ErrNotSignedIn
	}
	if err != nil {
		return auth.Identity{}, false, err
	}
	return id, renewed, nil
}

// errNotSignedIn is a service call that needs a signed-in member, made
// without one: the request pipeline should have refused it.
var errNotSignedIn = errors.New("no signed-in member in the context")

// Me returns the signed-in member, their email and their household.
func (s *AccountService) Me(ctx context.Context) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	var me Me
	err := s.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		me, err = s.load(ctx, id.MemberID, nil)
		return err
	})
	return me, err
}

// UpdateLanguage saves the signed-in member's language, which then wins over
// the request's for everything they read.
func (s *AccountService) UpdateLanguage(ctx context.Context, language string) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	language = supportedLanguage(language)
	now := s.Now()
	var me Me
	err := s.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		m, err := s.Members.UpdateLanguage(ctx, id.MemberID, language, now)
		if err != nil {
			return err
		}
		me, err = s.load(ctx, id.MemberID, &m)
		return err
	})
	if err != nil {
		return Me{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member language changed",
		slog.String(observability.KeyMemberID, id.MemberID.String()), slog.String(keyLanguage, language))
	return me, nil
}

// load reads a member (unless given), their email and their household,
// inside a household transaction.
func (s *AccountService) load(ctx context.Context, memberID uuid.UUID, member *repository.Member) (Me, error) {
	if member == nil {
		m, err := s.Members.Get(ctx, memberID)
		if err != nil {
			return Me{}, err
		}
		member = &m
	}
	h, err := s.Households.Get(ctx)
	if err != nil {
		return Me{}, err
	}
	c, err := s.Credentials.GetByMember(ctx, memberID)
	if err != nil {
		return Me{}, err
	}
	return Me{Member: *member, Email: c.Email, Household: h}, nil
}

// maybeSweep deletes expired sessions and stale counters, once every
// sweepEvery sign-ins and creations. A failure is logged, not returned: the
// request it rides on has done its work.
func (s *AccountService) maybeSweep(ctx context.Context) {
	if s.calls.Add(1)%sweepEvery != 0 {
		return
	}
	now := s.Now()
	var swept int64
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		n, err := s.Sessions.DeleteExpired(ctx, now)
		if err != nil {
			return err
		}
		swept += n
		if n, err = s.Throttles.DeleteStale(ctx, now.Add(-staleAfter)); err != nil {
			return err
		}
		swept += n
		n, err = s.RateLimits.DeleteStale(ctx, now.Add(-max(staleAfter, s.cfg.CreationWindow)))
		swept += n
		return err
	})
	log := observability.FromContext(ctx)
	if err != nil {
		log.LogAttrs(ctx, slog.LevelWarn, "sweeping expired sessions and counters failed", observability.Err(err))
		return
	}
	log.LogAttrs(ctx, slog.LevelDebug, "expired sessions and counters swept", slog.Int64(keySwept, swept))
}

// tzNameRe is the shape of an IANA time zone name.
var tzNameRe = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+){0,2}$`)

// ValidTimeZone reports whether name is an IANA time zone name the server
// can load. "Local" (the server's own zone) is not one.
func ValidTimeZone(name string) bool {
	if len(name) > 64 || name == "Local" || !tzNameRe.MatchString(name) {
		return false
	}
	_, err := time.LoadLocation(name)
	return err == nil
}

// plausibleEmail accepts what looks like an address: something, an @,
// something, without spaces. Whether it receives mail is not checked: the
// app sends none.
func plausibleEmail(email string) bool {
	if email == "" || utf8.RuneCountInString(email) > maxEmailChars || strings.ContainsFunc(email, isSpace) {
		return false
	}
	at := strings.LastIndexByte(email, '@')
	return at > 0 && at < len(email)-1
}

func isSpace(r rune) bool { return r == ' ' || r == '\t' || r == '\n' || r == '\r' || r == '\v' || r == '\f' }

// supportedLanguage is lang if the app is translated into it, else English.
func supportedLanguage(lang string) string {
	for _, l := range Languages {
		if l == lang {
			return l
		}
	}
	return Languages[0]
}

// rateLimitKey is the key a fixed-window counter is stored under.
func rateLimitKey(limit, value string) []byte {
	sum := sha256.Sum256([]byte("homeganizr rate limit\x00" + limit + "\x00" + value))
	return sum[:]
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
	if len(token) != base64.RawURLEncoding.EncodedLen(sessionTokenBytes) {
		return nil, false
	}
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != sessionTokenBytes {
		return nil, false
	}
	sum := sha256.Sum256(raw)
	return sum[:], true
}
