package service

import (
	"context"
	"errors"
	"log/slog"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Transactor runs fn in one database transaction.
type Transactor interface {
	Do(ctx context.Context, fn func(ctx context.Context) error) error
	// DoSnapshot runs fn in a read-only transaction in which every read sees
	// the same moment. A write in it fails.
	DoSnapshot(ctx context.Context, fn func(ctx context.Context) error) error
}

// Why a request about an account is refused. The handler turns each into
// its answer; none of them is a failure of the server.
var (
	ErrInvalidName        = errors.New("the name is empty once trimmed or shows no visible character")
	ErrNameTooLong        = errors.New("the name is longer than 80 characters")
	ErrNameUnusable       = errors.New("the name holds control characters")
	ErrInvalidEmail       = errors.New("the email is not an email address")
	ErrPasswordTooShort   = errors.New("the password is shorter than 10 characters")
	ErrPasswordTooLong    = errors.New("the password is longer than 256 characters")
	ErrInvalidTimeZone    = errors.New("the time zone is not one the server can load")
	ErrInvalidCredentials = errors.New("the email and password do not go together")
)

// Which limit refused a request (TooManyError.Limit).
const (
	LimitSignIn      = "sign_in"      // too many wrong sign-in tries
	LimitSetup       = "setup"        // too many wrong setup codes
	LimitPreview     = "preview"      // too many schedule previews from one member
	LimitPlaceWrites = "place_writes" // too many changes to places and items from one member
	LimitSearch      = "search"       // too many searches from one member
	LimitPictures    = "pictures"     // too many pictures sent by one member
	LimitTaskWrites  = "task_writes"  // too many changes to tasks from one member
)

// TooManyError refuses a request for a while: too many tries or requests.
type TooManyError struct {
	Limit      string
	RetryAfter time.Duration
}

func (e *TooManyError) Error() string { return "refused for a while: too many requests" }

// Wait is how long the client is asked to wait, for a caller that cannot
// name this package's type (the agent endpoint's gate).
func (e *TooManyError) Wait() time.Duration { return e.RetryAfter }

// The rules for names and passwords (docs/product.md, "Joining and signing
// in"), counted in characters, not bytes.
const (
	maxNameChars     = 80
	minPasswordChars = 10
	maxPasswordChars = 256
	maxEmailChars    = 254
)

// MemberColours are the colour markers, in the order they are handed out.
var MemberColours = []string{"magenta", "yellow", "lime", "violet", "sky"}

// Languages are the languages a member can choose; the first is the default.
var Languages = []string{"en", "fr", "es"}

// TimeFormats are the time formats a member can choose: times of day on a
// 12-hour clock, or on a 24-hour clock.
var TimeFormats = []string{string(i18n.H12), string(i18n.H24)}

// ErrInvalidTimeFormat is a time format that is not one of TimeFormats.
var ErrInvalidTimeFormat = errors.New("the time format is not one the app knows")

// EffectiveTimeFormat is the time format in effect for member m: the one
// they chose, or while they have chosen none, the one of their language
// (12-hour in English, 24-hour in French and Spanish).
func EffectiveTimeFormat(m store.Member) i18n.TimeFormat {
	return timeFormatFor(m.TimeFormat, m.Language)
}

// timeFormatFor is the time format in effect for a member who chose chosen
// ("" for none) and reads language.
func timeFormatFor(chosen, lang string) i18n.TimeFormat {
	if slices.Contains(TimeFormats, chosen) {
		return i18n.TimeFormat(chosen)
	}
	tag, err := language.Parse(lang)
	if err != nil {
		tag = i18n.English
	}
	return i18n.DefaultTimeFormat(tag)
}

// Log keys of the account lines.
const (
	keyTimeFormat = "time_format"
	keyLimit      = "limit"
	keyPauseMS    = "pause_ms"
)

// AccountConfig is what the operator decides.
type AccountConfig struct {
	// EmailLimit wrong sign-in tries for one email, from every address
	// together, within EmailWindow pause that email (tries.go).
	EmailLimit  int
	EmailWindow time.Duration
	// NetworkLimit wrong sign-in tries from one IPv6 /48 within
	// NetworkWindow pause that /48 (tries.go).
	NetworkLimit int
	// SharedAccounts: many strangers sign in as the same member (a public
	// demo). A member then has up to SharedMaxDevices devices, and is shown
	// only the one in use, and one client starts only SharedSignIns sessions
	// an hour on new devices (countSharedSignIn).
	SharedAccounts bool
}

// AccountDeps are the account service's collaborators.
type AccountDeps struct {
	Households  store.HouseholdRepository
	Members     store.MemberRepository
	Credentials store.CredentialRepository
	Sessions    store.SessionRepository
	// Places gives a new household its Home.
	Places store.PlaceRepository
	// PasswordResets is swept with the rest.
	PasswordResets store.PasswordResetRepository
	// EmailChanges is swept with the rest, and ended by a new password.
	EmailChanges store.EmailChangeRepository
	// TwoStep is the second step of signing in (second_step.go), swept with the
	// rest.
	TwoStep store.TwoStepRepository
	// Connections are the assistants connected with OAuth and what waits for a
	// member's approval (connect.go): the latter is swept with the rest, and
	// ended by a new password.
	Connections store.AgentConnectionRepository
	// Devices remembers the browsers that signed in (devices.go).
	Devices   store.DeviceRepository
	Tx        Transactor
	Passwords *Passwords
	Now       func() time.Time
	// Events delivers what changed to the open screens. Nil publishes
	// nothing.
	Events events.Publisher
	// Limits keeps the counts of the sign-in and mail limits, so that they
	// outlast the process. Nil counts them in memory.
	Limits store.LimitStore
}

// AccountService signs members in and out, and tells who a session belongs
// to.
type AccountService struct {
	AccountDeps
	cfg AccountConfig
	// tries counts the wrong tries at a password, and at the setup code,
	// while Limits does not.
	tries *tryCounter
	// hashingWarn keeps the hashing queue's refusals to a few Warns, however
	// many there are.
	hashingWarn *warnLimiter
	// sharedSignIns counts the sign-ins to shared accounts (devices.go).
	sharedSignIns *requestLimiter
}

// NewAccountService returns the service.
func NewAccountService(deps AccountDeps, cfg AccountConfig) *AccountService {
	return &AccountService{
		AccountDeps: deps, cfg: cfg,
		tries:         newTryCounter(maxCounters),
		hashingWarn:   newWarnLimiter(hashingWarnEvery),
		sharedSignIns: newRequestLimiter(deps.Limits, "shared_sign_ins"),
	}
}

// Client is the network a request comes from, in the forms limits are kept
// by.
type Client struct {
	// Address is the address (clientaddr.Key): an IPv4 address, or an IPv6
	// address's /64.
	Address string
	// Network is its wider network (clientaddr.NetworkKey): an IPv6
	// address's /48, or "" for none.
	Network string
}

// Me is a member, their sign-in email and the household.
type Me struct {
	Member    store.Member
	Email     string
	Household store.Household
}

// now is the service's clock, to the microsecond: the precision the
// database keeps, so that what is saved reads back equal.
func (s *AccountService) now() time.Time { return s.Now().Truncate(time.Microsecond) }

// cleanPersonName is a person's name as it is stored: the space separators
// (Unicode Zs) at both ends dropped, then 1 to 80 characters with at least
// one visible base, and no control character, line separator or paragraph
// separator anywhere, the ends included: nothing else is trimmed away before
// it is judged. The same rule for the household's owner and an invited
// member.
func cleanPersonName(raw string) (string, error) {
	name := strings.TrimFunc(raw, func(r rune) bool { return unicode.Is(unicode.Zs, r) })
	switch n := utf8.RuneCountInString(name); {
	case n < 1:
		return "", ErrInvalidName
	case n > maxNameChars:
		return "", ErrNameTooLong
	}
	if strings.ContainsFunc(name, func(r rune) bool { return unusableInName(r) || unicode.In(r, unicode.Zl, unicode.Zp) }) {
		return "", ErrNameUnusable
	}
	if !strings.ContainsFunc(name, func(r rune) bool {
		// Marks and private-use characters can accompany a visible base.
		return visibleInName(r) && !unicode.In(r, unicode.M, unicode.Co)
	}) {
		return "", ErrInvalidName
	}
	return name, nil
}

// checkNewPassword applies the rule for a password a person chooses: 10 to
// 256 characters, counted as characters, with no other rule.
func checkNewPassword(password string) error {
	switch n := utf8.RuneCountInString(password); {
	case n < minPasswordChars:
		return ErrPasswordTooShort
	case n > maxPasswordChars:
		return ErrPasswordTooLong
	}
	return nil
}

// publish hands a change to the open screens, when there is a publisher.
func (s *AccountService) publish(ctx context.Context, to events.Audience, msg events.Message) {
	if s.Events != nil {
		s.Events.Publish(ctx, to, msg)
	}
}

// errNotSignedIn is a service call that needs a signed-in member, made
// without one: the request pipeline should have refused it.
var errNotSignedIn = errors.New("no signed-in member in the context")

// Me returns the signed-in member, their email and the household.
func (s *AccountService) Me(ctx context.Context) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	var me Me
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		me, err = s.load(ctx, id.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		// Removed while this request was on its way.
		return Me{}, auth.ErrNotSignedIn
	}
	return me, err
}

// ErrNoPreference is a change of the member's own settings that names none
// of them (the contract requires one).
var ErrNoPreference = errors.New("no setting to change")

// UpdatePreferences saves the signed-in member's own settings: their
// language, which then wins over the request's for everything they read,
// and their time format, how times of day are written for them ("h12" or
// "h24"; once chosen, it stays whatever the language). A setting given as
// "" keeps its value. A language the app is not translated into is saved as
// English; a time format it does not know is ErrInvalidTimeFormat. Every
// open screen of the member is told (me.updated).
func (s *AccountService) UpdatePreferences(ctx context.Context, lang, timeFormat string) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	if lang == "" && timeFormat == "" {
		return Me{}, ErrNoPreference
	}
	if lang != "" {
		lang = supportedLanguage(lang)
	}
	if timeFormat != "" && !slices.Contains(TimeFormats, timeFormat) {
		return Me{}, ErrInvalidTimeFormat
	}
	now := s.now()
	var me Me
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		_, err := s.Members.UpdatePreferences(ctx, id.MemberID, store.MemberPreferences{Language: lang, TimeFormat: timeFormat}, now)
		if err != nil {
			return err
		}
		// Read again, in one statement with the household: the member's
		// version counts a change of the time zone too. The update holds
		// the member's row, so a change of the time zone waits for this
		// transaction, and what is read here is what this save commits.
		me, err = s.load(ctx, id.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		// Removed while this request was on its way: the update waited for
		// the removal and found no row.
		return Me{}, auth.ErrNotSignedIn
	}
	if err != nil {
		return Me{}, err
	}
	attrs := []slog.Attr{slog.String(observability.KeyMemberID, id.MemberID.String())}
	if lang != "" {
		attrs = append(attrs, slog.String(keyLanguage, lang))
	}
	if timeFormat != "" {
		attrs = append(attrs, slog.String(keyTimeFormat, timeFormat))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member preferences changed", attrs...)
	// Every open screen of the member follows, this one included.
	s.publish(ctx, events.ToMember(id.MemberID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	return me, nil
}

// load reads a member, their email and the household, inside a transaction. The
// member and the household come from one statement: the member's version counts
// what changes in either.
func (s *AccountService) load(ctx context.Context, memberID uuid.UUID) (Me, error) {
	m, h, err := s.Members.GetWithHousehold(ctx, memberID)
	if err != nil {
		return Me{}, err
	}
	c, err := s.Credentials.GetByMember(ctx, memberID)
	if err != nil {
		return Me{}, err
	}
	return Me{Member: m, Email: c.Email, Household: h}, nil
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

// unusableInName: a control character, or a character that reorders the
// text around it (bidirectional controls), which would change how other
// members read what follows the name. Other invisible formatting
// characters, such as the joiner inside an emoji, are allowed.
func unusableInName(r rune) bool {
	switch r {
	case '\u061C', '\u200E', '\u200F', '\u202A', '\u202B', '\u202C', '\u202D', '\u202E',
		'\u2066', '\u2067', '\u2068', '\u2069':
		return true
	}
	return unicode.Is(unicode.Cc, r)
}

// visibleInName reports whether r shows something on its own: not a space,
// not a formatting character (the zero-width ones included), not one of the
// characters Unicode says to ignore when they cannot be shown (such as the
// Hangul fillers and the variation selectors), and not the blank Braille
// pattern, which also shows nothing.
func visibleInName(r rune) bool {
	return !unicode.IsSpace(r) && !unicode.Is(unicode.Cf, r) && !unicode.Is(unicode.Other_Default_Ignorable_Code_Point, r) &&
		!unicode.Is(unicode.Variation_Selector, r) && r != '\u2800'
}

// supportedLanguage is lang if the app is translated into it, else English.
func supportedLanguage(lang string) string {
	for _, l := range Languages {
		if l == lang {
			return l
		}
	}
	return Languages[0]
}
