package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about a forgotten password is refused. The handler turns
// each into its answer; none of them is a failure of the server.
var (
	ErrPasswordResetUnavailable = errors.New("password reset emails cannot be accepted for delivery right now")
	ErrPasswordResetLink        = errors.New("the password reset link is unusable")
	ErrPasswordResetSignedIn    = errors.New("choosing a new password with a link requires signing out")
)

const (
	// LimitPasswordResetRequest names the limits on asking for a link
	// (TooManyError.Limit).
	LimitPasswordResetRequest = "password_reset_request"
	// LimitPasswordReset names the limits on using a link.
	LimitPasswordReset = "password_reset"

	// passwordResetWindow is the window of every hourly password reset
	// limit; passwordResetRecipientCooldown the one-a-minute rule per
	// address.
	passwordResetWindow            = time.Hour
	passwordResetRecipientCooldown = time.Minute
	// passwordResetCleanupTimeout bounds the work the worker does after the
	// send (retiring the earlier links, or the new one when the send
	// failed), which runs even when the worker is stopping.
	passwordResetCleanupTimeout = 5 * time.Second
)

// Defaults of PasswordResetConfig (the configuration's defaults).
const (
	DefaultPasswordResetLifetime            = time.Hour
	DefaultPasswordResetRequestLimit        = 5
	DefaultPasswordResetRequestNetworkLimit = 50
	DefaultPasswordResetRecipientLimit      = 5
)

// PasswordResetConfig is what the operator decides about reset links.
type PasswordResetConfig struct {
	// Lifetime is how long a link works, from when it is stored.
	Lifetime time.Duration
	// RequestLimit requests from one network address (an IPv6 /64) per
	// hour, and RequestNetworkLimit from one IPv6 /48; past either, 429.
	RequestLimit        int
	RequestNetworkLimit int
	// RecipientLimit emails to one address per hour, besides one a minute;
	// past either, nothing is sent and the answer is the same.
	RecipientLimit int
}

// PasswordResetService lets a member who no longer knows their password get
// back in by email (docs/product.md, "Forgotten password"). Its emails have
// a delivery queue of their own.
type PasswordResetService struct {
	accounts *AccountService
	mail     *MailQueue
	origin   string
	resets   store.PasswordResetRepository
	cfg      PasswordResetConfig
	// requests counts the links asked for and the tries at using one.
	requests *requestLimiter
}

// NewPasswordResetService returns the service. mail is the reset
// emails' own delivery queue, and origin the public web address their links
// open.
func NewPasswordResetService(accounts *AccountService, mail *MailQueue, origin string, resets store.PasswordResetRepository, cfg PasswordResetConfig) *PasswordResetService {
	return &PasswordResetService{accounts: accounts, mail: mail, origin: origin, resets: resets, cfg: cfg, requests: newRequestLimiter(accounts.Limits, "password_resets")}
}

// passwordResetDelivery is one reset email to send: the address in its
// stored form (StoredEmail), the link's token and its hash. Nothing else: whether
// the address belongs to a member is only looked up by the worker.
type passwordResetDelivery struct {
	email, token, requestID string
	hash                    []byte
}

// Request asks for a reset link to be emailed to email. It does the same
// work, counts the same and gives the same answer whether or not the
// email belongs to a member: it checks the address's shape
// (ErrInvalidEmail), counts the request against the network address and its
// IPv6 /48 (*TooManyError, whatever the email), reserves a place in the
// delivery queue (ErrPasswordResetUnavailable when it is full, whatever the
// email), counts the email against its own limits (one a minute,
// RecipientLimit an hour; past either nothing is sent, silently), and hands
// the delivery to the worker. Only the worker, after the answer, looks the
// address up; it sends nothing to an address without a member.
func (s *PasswordResetService) Request(ctx context.Context, email string, client Client) error {
	email, err := StoredEmail(email)
	if err != nil {
		return err
	}
	now := s.accounts.now()
	if _, err := s.requests.count(ctx, now, clientLimits(LimitPasswordResetRequest, client, s.cfg.RequestLimit, s.cfg.RequestNetworkLimit, passwordResetWindow)...); err != nil {
		return err
	}
	// Reserve delivery capacity before the recipient is counted: while the
	// queue is full, every request gets the same answer.
	slot, err := s.mail.reserve()
	if err != nil {
		return ErrPasswordResetUnavailable
	}
	defer slot.release()
	// Past the recipient's limits the email is silently not sent. They go by
	// the address alone, so a member's and any other are counted alike.
	_, err = s.requests.count(ctx, now,
		requestLimit{name: LimitPasswordResetRequest, per: perMailbox, value: email, max: 1, window: passwordResetRecipientCooldown},
		requestLimit{name: LimitPasswordResetRequest, per: perMailbox, value: email, max: s.cfg.RecipientLimit, window: passwordResetWindow},
	)
	if err != nil {
		return nil
	}
	token, hash, err := newSessionToken()
	if err != nil {
		return err
	}
	job := passwordResetDelivery{email: email, token: token, hash: hash, requestID: observability.RequestIDFrom(ctx)}
	// The reservation guarantees this send fits. It is handed off even if
	// the request has since been cancelled.
	slot.send(mailJob{run: func(ctx context.Context) { s.deliver(ctx, job) }})
	return nil
}

// deliver runs in the delivery worker, after the request was answered. It
// stores the link for the member whose address it is, if any, sends the
// email in the member's language, then retires the member's earlier links
// once the mail server has accepted the new one; when the send fails, it
// deletes the new link and leaves the earlier ones working. An address with
// no member gets nothing, and nothing is stored or logged for it.
func (s *PasswordResetService) deliver(ctx context.Context, job passwordResetDelivery) {
	ctx = observability.WithRequestID(ctx, job.requestID)
	log := observability.FromContext(ctx)
	reset, lang, err := s.issue(ctx, job)
	if errors.Is(err, store.ErrNotFound) {
		return
	}
	if err == nil {
		if err = s.mail.deliver(ctx, s.message(job, lang)); err != nil {
			s.discard(ctx, reset, job.hash)
		}
	}
	attrs := resetAttrs(reset)
	switch {
	case errors.Is(err, context.Canceled):
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "password reset delivery failed", append(attrs, observability.Err(err))...)
	default:
		s.supersede(ctx, reset, job.hash)
		log.LogAttrs(ctx, slog.LevelInfo, "password reset email sent", attrs...)
	}
}

// resetAttrs are the ids a log line about a link carries: none before the
// link is stored.
func resetAttrs(reset store.PasswordReset) []slog.Attr {
	if reset.MemberID == uuid.Nil {
		return nil
	}
	return []slog.Attr{slog.String(observability.KeyMemberID, reset.MemberID.String())}
}

// issue finds the member whose live credential has the delivery's address,
// then stores the link for them and reads their language, in one transaction
// that holds the member's row: a removal under way is waited
// for, and then no link is stored. store.ErrNotFound when no current member
// has the address. It has its own bounded budget, so the send that follows
// has the whole of its own.
func (s *PasswordResetService) issue(ctx context.Context, job passwordResetDelivery) (store.PasswordReset, string, error) {
	ctx, cancel := context.WithTimeout(ctx, mailLookupTimeout)
	defer cancel()
	a := s.accounts
	var (
		reset store.PasswordReset
		lang  string
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		cred, err := a.Credentials.FindByEmail(ctx, job.email)
		if err != nil {
			return err
		}
		// Exclusively: a change of the member's email or password under way,
		// which ends their links, takes turns with this.
		if err := a.Members.HoldExclusive(ctx, cred.MemberID); err != nil {
			return err
		}
		// Read again under the lock: when the member's email changed
		// meanwhile, no link to their account goes to the earlier address.
		if cred, err = a.Credentials.GetByMember(ctx, cred.MemberID); err != nil {
			return err
		} else if cred.Email != job.email {
			return store.ErrNotFound
		}
		now := a.now()
		reset = store.PasswordReset{MemberID: cred.MemberID, ExpiresAt: now.Add(s.cfg.Lifetime)}
		if err := s.resets.Create(ctx, reset, job.hash, now); err != nil {
			return err
		}
		m, err := a.Members.Get(ctx, cred.MemberID)
		lang = m.Language
		return err
	})
	if err != nil {
		return store.PasswordReset{}, "", err
	}
	return reset, lang, nil
}

// discard deletes a link whose email will not be sent. It runs even when the
// worker is stopping; a failure is logged at Warn (the link then simply runs
// out).
func (s *PasswordResetService) discard(ctx context.Context, reset store.PasswordReset, hash []byte) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), passwordResetCleanupTimeout)
	defer cancel()
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error { return s.resets.Delete(ctx, hash) })
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "unsent password reset link not deleted",
			append(resetAttrs(reset), observability.Err(err))...)
	}
}

// supersede retires the member's earlier links, once the mail server has
// accepted the new one. It runs even when the worker is stopping; a failure
// is logged at Warn (the earlier links then run out on their own).
func (s *PasswordResetService) supersede(ctx context.Context, reset store.PasswordReset, hash []byte) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), passwordResetCleanupTimeout)
	defer cancel()
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		// As a use of a link does, so that the two take turns.
		if err := s.accounts.Members.HoldExclusive(ctx, reset.MemberID); err != nil {
			return err
		}
		return s.resets.DeleteEarlier(ctx, hash)
	})
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "earlier password reset links not retired",
			append(resetAttrs(reset), observability.Err(err))...)
	}
}

// message is the reset email in the member's saved language. It carries no
// text anyone typed, and states how long the link works: in hours when the
// lifetime is a whole number of them, in minutes otherwise.
func (s *PasswordResetService) message(job passwordResetDelivery, language string) mail.Message {
	lang := i18n.Match(language)
	body, count := i18n.MailPasswordResetBodyMinutes, int(s.cfg.Lifetime/time.Minute)
	if s.cfg.Lifetime%time.Hour == 0 {
		body, count = i18n.MailPasswordResetBodyHours, int(s.cfg.Lifetime/time.Hour)
	}
	link := s.origin + "/reset-password#token=" + job.token
	label, line := linkLine(lang, i18n.MailPasswordResetLink, link)
	return mail.Message{
		To:       job.email,
		Subject:  i18n.Render(lang, i18n.MailPasswordResetSubject, nil),
		Text:     i18n.RenderPlural(lang, body, count, nil),
		Link:     link,
		LinkText: label,
		LinkLine: line,
	}
}

// Reset uses the link whose token is given to set password as the member's
// new password: in one transaction it uses the link up (and every other link
// of the member) and the member's waiting change of email, writes the new
// password verifier, ends every session of
// the member and creates the session it returns. The member's access tokens
// are left as they are, and so are the counts of wrong sign-in tries. Every unusable link
// (unknown, used, replaced, expired, of a removed member) gets
// ErrPasswordResetLink; a password shorter than the rule,
// ErrPasswordTooShort, with the link still usable. A request presenting an
// active session gets ErrPasswordResetSignedIn and changes nothing. After the
// commit, the member's other open windows are sent session.ended. A member who
// has two-step sign-in on keeps it: they get no session but the way to the
// second step, as at signing in.
func (s *PasswordResetService) Reset(ctx context.Context, token, password string, client Client) (SignedIn, error) {
	if _, signedIn := auth.From(ctx); signedIn {
		return SignedIn{}, ErrPasswordResetSignedIn
	}
	a := s.accounts
	if _, err := s.requests.count(ctx, a.now(), clientLimits(LimitPasswordReset, client, linkAddressTries, linkNetworkTries, linkAttemptWindow)...); err != nil {
		return SignedIn{}, err
	}
	hash, ok := sessionTokenHash(token)
	if !ok {
		return SignedIn{}, ErrPasswordResetLink
	}
	var reset store.PasswordReset
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		reset, err = s.resets.Get(ctx, hash)
		return err
	})
	if errors.Is(err, store.ErrNotFound) || (err == nil && !a.now().Before(reset.ExpiresAt)) {
		return SignedIn{}, ErrPasswordResetLink
	}
	if err != nil {
		return SignedIn{}, err
	}
	// Only a known, live link is counted. The hash of the decoded token is the
	// key, so other encodings of a token cannot start a new count.
	if _, err := s.requests.count(ctx, a.now(), linkLimit(LimitPasswordReset, hash)); err != nil {
		return SignedIn{}, err
	}
	if err := checkNewPassword(password); err != nil {
		return SignedIn{}, err
	}
	release, err := a.admit(ctx, LimitPasswordReset, client.Address)
	if err != nil {
		return SignedIn{}, err
	}
	passwordHash, err := a.Passwords.Hash(ctx, password)
	release()
	if err != nil {
		return SignedIn{}, err
	}
	sessionToken, sessionHash, err := newSessionToken()
	if err != nil {
		return SignedIn{}, err
	}
	now := a.now()
	var (
		me     Me
		grant  deviceGrant
		second *SecondStep
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		// The member's row first: a removal, a sign-in and another use of one
		// of the member's links take turns with this.
		if err := a.Members.HoldExclusive(ctx, reset.MemberID); err != nil {
			return err
		}
		expires, err := s.resets.Use(ctx, reset.MemberID, hash)
		if err != nil {
			return err
		}
		// Judged now: the wait for the member's row can be long.
		if !a.now().Before(expires) {
			return ErrPasswordResetLink
		}
		if err := a.Credentials.SetPassword(ctx, reset.MemberID, passwordHash, now); err != nil {
			return err
		}
		if err := s.resets.DeleteAllOf(ctx, reset.MemberID); err != nil {
			return err
		}
		// A change of email that someone with the old password asked for.
		if _, err := a.EmailChanges.Delete(ctx, reset.MemberID); err != nil {
			return err
		}
		if err := a.Devices.RemoveAllBut(ctx, reset.MemberID, uuid.Nil, now); err != nil {
			return err
		}
		if _, err := a.Sessions.DeleteAllOf(ctx, reset.MemberID); err != nil {
			return err
		}
		// A set-up, or a sign-in that waits for a code, which someone with the
		// old password began.
		if err := a.TwoStep.DropWaiting(ctx, reset.MemberID); err != nil {
			return err
		}
		// And an assistant that waits for their approval, for the same reason.
		if err := a.Connections.DropApprovals(ctx, reset.MemberID); err != nil {
			return err
		}
		on, err := a.hasTwoStep(ctx, reset.MemberID)
		if err != nil {
			return err
		}
		if on {
			second, err = a.beginSecondStep(ctx, reset.MemberID, nil, now)
			return err
		}
		// Every device of the member was forgotten with their sessions: the
		// browser that used the link is remembered afresh.
		if grant, err = a.startSession(ctx, reset.MemberID, sessionHash, now, nil); err != nil {
			return err
		}
		me, err = a.load(ctx, reset.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return SignedIn{}, ErrPasswordResetLink
	}
	if err != nil {
		return SignedIn{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "password reset", resetAttrs(reset)...)
	// Every session of the member is gone: their other windows drop to
	// sign-in now rather than at their next check. The new session has no
	// connection yet: this browser has not had its answer.
	a.publish(ctx, events.ToMember(reset.MemberID), events.Message{Type: events.TypeSessionEnded})
	if second != nil {
		return SignedIn{SecondStep: second}, nil
	}
	a.sessionStarted(ctx, reset.MemberID, grant)
	return SignedIn{Me: me, Token: sessionToken}, nil
}
