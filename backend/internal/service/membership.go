package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/lookup"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// Why a request about who belongs to a household is refused. The handler
// turns each into its answer; none of them is a failure of the server.
var (
	ErrNotOwner             = errors.New("only the household's owner may manage its members and invites")
	ErrMemberNotFound       = errors.New("there is no such member in the household")
	ErrOwnerCannotBeRemoved = errors.New("the household's owner cannot remove themselves")
	ErrMembersBusy          = errors.New("the household's members are being changed by other requests: try again")
	ErrInviteNotFound       = errors.New("there is no such waiting invite in the household")
	ErrAlreadyInvited       = errors.New("the email already has a waiting invite in the household")
	ErrHouseholdFull        = errors.New("the household already holds the most people it can")
	ErrInviteUnavailable    = errors.New("invite emails cannot be accepted for delivery right now")
	ErrInviteLink           = errors.New("the invite link is unusable")
	ErrInviteSignedIn       = errors.New("joining with an invite requires signing out")
)

const (
	// MaxHouseholdPeople is the most people a household holds, members and
	// waiting invites together: one per colour marker.
	MaxHouseholdPeople = 5
	// DefaultInviteLifetime is how long an invite's link works after it was
	// sent.
	DefaultInviteLifetime = 7 * 24 * time.Hour
	// DefaultInviteMailLimit is how many invite emails one household may
	// send per inviteMailWindow.
	DefaultInviteMailLimit = 20

	// LimitInvites names the limits on invite emails (TooManyError.Limit).
	LimitInvites = "invites"
	// LimitAcceptInvite names the limits on joining with a link.
	LimitAcceptInvite = "accept_invite"

	limitInviteHousehold   = "invite_household"
	limitInviteRecipient   = "invite_household_recipient"
	limitInviteDelivery    = "invite_recipient"
	limitAcceptInviteToken = "accept_invite_token"

	inviteMailWindow        = time.Hour
	inviteRecipientCooldown = time.Minute
)

// MembershipConfig is what the operator decides about invites.
type MembershipConfig struct {
	// InviteLifetime is how long an invite's link works after it was sent.
	InviteLifetime time.Duration
	// HouseholdMailLimit invite emails one household may send per hour.
	HouseholdMailLimit int
}

// MembershipService manages who belongs to a household: the owner invites,
// sends again, withdraws and removes; a person joins with the emailed link.
// Invite emails go through the same bounded delivery queue and worker as the
// household confirmation emails.
type MembershipService struct {
	accounts *AccountService
	mail     *Confirmations
	invites  store.InviteRepository
	// tasks is the household's tasks lock, taken before a member's row when
	// a member is removed (store.TaskRepository's Lock).
	tasks TasksLock
	cfg   MembershipConfig
}

// NewMembershipService returns the service. mail is the delivery queue the
// confirmation emails use.
func NewMembershipService(accounts *AccountService, mail *Confirmations, invites store.InviteRepository, tasks TasksLock, cfg MembershipConfig) *MembershipService {
	return &MembershipService{accounts: accounts, mail: mail, invites: invites, tasks: tasks, cfg: cfg}
}

// owner returns the signed-in member, inside a household transaction, when
// they own the household; ErrNotOwner otherwise.
func (s *MembershipService) owner(ctx context.Context) (store.Member, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Member{}, errNotSignedIn
	}
	m, err := s.accounts.Members.Get(ctx, id.MemberID)
	if errors.Is(err, store.ErrNotFound) {
		// Removed while this request was on its way.
		return store.Member{}, ErrNotOwner
	}
	if err != nil {
		return store.Member{}, err
	}
	if !m.Owner {
		return store.Member{}, ErrNotOwner
	}
	return m, nil
}

// ListInvites returns the household's waiting invites, the oldest first,
// expired ones included. Owner only.
func (s *MembershipService) ListInvites(ctx context.Context) ([]store.Invite, error) {
	var invites []store.Invite
	err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		if _, err := s.owner(ctx); err != nil {
			return err
		}
		var err error
		invites, err = s.invites.List(ctx)
		return err
	})
	return invites, err
}

// Invite stores a waiting invite for name and email and hands its email to
// the delivery worker. Owner only. The answer, and the work done before it,
// are the same whether or not the address has an account anywhere: only
// the worker looks, after the answer, and sends either the link or a short
// note without one.
func (s *MembershipService) Invite(ctx context.Context, name, email string) (store.Invite, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Invite{}, errNotSignedIn
	}
	var inviter store.Member
	err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		inviter, err = s.owner(ctx)
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	name, err = cleanPersonName(name)
	if err != nil {
		return store.Invite{}, err
	}
	email = NormalizeEmail(email)
	if !plausibleEmail(email) || !mail.ValidAddress(email) {
		return store.Invite{}, ErrInvalidEmail
	}
	// The refusals the owner's own list explains come first, so that they
	// cost no invite email from the household's allowance. They are checked
	// again under the household's lock below.
	if err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error { return s.room(ctx, email) }); err != nil {
		return store.Invite{}, err
	}

	slot, err := s.mail.reserveMail()
	if err != nil {
		return store.Invite{}, ErrInviteUnavailable
	}
	defer slot.release()
	deliver, err := s.mailLimits(ctx, id.HouseholdID, email)
	if err != nil {
		return store.Invite{}, err
	}
	token, hash, err := newSessionToken()
	if err != nil {
		return store.Invite{}, err
	}
	inviteID, err := uuid.NewV7()
	if err != nil {
		return store.Invite{}, fmt.Errorf("invite id: %w", err)
	}
	now := s.accounts.now()
	var invite store.Invite
	err = s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		if err := s.accounts.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		if err := s.room(ctx, email); err != nil {
			return err
		}
		var err error
		invite, err = s.invites.Create(ctx, store.NewInvite{
			ID: inviteID, TokenHash: hash, Name: name, Email: email, At: now, ExpiresAt: now.Add(s.cfg.InviteLifetime),
		})
		if errors.Is(err, store.ErrAlreadyInvited) {
			return ErrAlreadyInvited
		}
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	s.send(ctx, slot, deliver, invite, token, inviter)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member invited", slog.String(observability.KeyInviteID, invite.ID.String()))
	s.accounts.publish(ctx, events.ToMember(id.HouseholdID, inviter.ID), events.Message{Type: events.TypeInvitesChanged})
	return invite, nil
}

// room refuses an invite the household has no room for (ErrHouseholdFull),
// or one for an address that already has a waiting invite
// (ErrAlreadyInvited). Inside a household transaction.
func (s *MembershipService) room(ctx context.Context, email string) error {
	members, err := s.accounts.Members.List(ctx)
	if err != nil {
		return err
	}
	invites, err := s.invites.List(ctx)
	if err != nil {
		return err
	}
	if slices.ContainsFunc(invites, func(i store.Invite) bool { return i.Email == email }) {
		return ErrAlreadyInvited
	}
	if len(members)+len(invites) >= MaxHouseholdPeople {
		return ErrHouseholdFull
	}
	return nil
}

// Resend gives a waiting invite a fresh link, which lasts the invite
// lifetime from now (the previous one stops working), and emails it again
// by the same rule as a new invite. Owner only.
func (s *MembershipService) Resend(ctx context.Context, inviteID uuid.UUID) (store.Invite, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Invite{}, errNotSignedIn
	}
	var inviter store.Member
	var invite store.Invite
	err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		if inviter, err = s.owner(ctx); err != nil {
			return err
		}
		invite, err = s.invites.Get(ctx, inviteID)
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteNotFound
		}
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	slot, err := s.mail.reserveMail()
	if err != nil {
		return store.Invite{}, ErrInviteUnavailable
	}
	defer slot.release()
	deliver, err := s.mailLimits(ctx, id.HouseholdID, invite.Email)
	if err != nil {
		return store.Invite{}, err
	}
	token, hash, err := newSessionToken()
	if err != nil {
		return store.Invite{}, err
	}
	now := s.accounts.now()
	err = s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		invite, err = s.invites.Renew(ctx, inviteID, hash, now, now.Add(s.cfg.InviteLifetime))
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteNotFound
		}
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	s.send(ctx, slot, deliver, invite, token, inviter)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "invite sent again", slog.String(observability.KeyInviteID, invite.ID.String()))
	s.accounts.publish(ctx, events.ToMember(id.HouseholdID, inviter.ID), events.Message{Type: events.TypeInvitesChanged})
	return invite, nil
}

// Withdraw removes a waiting invite at once; its link stops working. Owner
// only.
func (s *MembershipService) Withdraw(ctx context.Context, inviteID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	var owner store.Member
	err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		var err error
		if owner, err = s.owner(ctx); err != nil {
			return err
		}
		err = s.invites.Delete(ctx, inviteID)
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteNotFound
		}
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "invite withdrawn", slog.String(observability.KeyInviteID, inviteID.String()))
	s.accounts.publish(ctx, events.ToMember(id.HouseholdID, owner.ID), events.Message{Type: events.TypeInvitesChanged})
	return nil
}

// mailLimits counts one invite email against the household's limits: at
// most HouseholdMailLimit an hour, and one a minute to one address. Beyond
// either it returns a *TooManyError, and nothing is sent. Both are the
// household's own counts, keyed by the household, so a refusal says nothing
// about any other household nor about whether the address has an account.
//
// A third count, one email a minute to one address from the whole
// deployment, protects the recipient from several households at once. It
// never refuses: past it, deliver is false and the email is silently not
// sent, as signup does, so an owner learns nothing of another household's
// invites; they can send again a minute later.
func (s *MembershipService) mailLimits(ctx context.Context, household uuid.UUID, email string) (deliver bool, err error) {
	a := s.accounts
	now := a.now()
	full, err := a.ceiling.reached(ctx, tableRateLimits, now, a.countRows(tableRateLimits))
	if err != nil {
		return false, err
	}
	// The address's minute first: a retry it refuses then does not use up
	// the household's hour.
	refusing := []confirmationLimit{
		{rateLimitKey(limitInviteRecipient, household.String()+"\x00"+email), 1, inviteRecipientCooldown},
		{rateLimitKey(limitInviteHousehold, household.String()), s.cfg.HouseholdMailLimit, inviteMailWindow},
	}
	recipient := confirmationLimit{rateLimitKey(limitInviteDelivery, email), 1, inviteRecipientCooldown}
	var retry time.Duration
	var created int64
	err = a.IdentityTx.Do(ctx, func(ctx context.Context) error {
		for _, l := range refusing {
			wait, err := a.hitConfirmationLimit(ctx, LimitInvites, l, now, full, &created)
			if err != nil {
				return err
			}
			if wait > 0 {
				retry = wait
				return nil
			}
		}
		wait, err := a.hitConfirmationLimit(ctx, LimitInvites, recipient, now, full, &created)
		deliver = err == nil && wait == 0
		return err
	})
	if err != nil {
		return false, err
	}
	a.ceiling.added(tableRateLimits, created)
	if retry > 0 {
		return false, &TooManyError{Limit: LimitInvites, RetryAfter: retry}
	}
	return deliver, nil
}

// inviteDelivery is one invite email to send: no password, and the names
// only to write them into the email.
type inviteDelivery struct {
	email, token, name, inviter, language, requestID string
	days                                             int
}

// send hands the invite's email to the worker, or gives the reserved place
// back when the deployment-wide cooldown holds it.
func (s *MembershipService) send(ctx context.Context, slot *mailSlot, deliver bool, invite store.Invite, token string, inviter store.Member) {
	if !deliver {
		return
	}
	job := inviteDelivery{
		email: invite.Email, token: token, name: invite.Name, inviter: inviter.Name, language: inviter.Language,
		requestID: observability.RequestIDFrom(ctx), days: lifetimeDays(s.cfg.InviteLifetime),
	}
	slot.send(func(ctx context.Context) { s.deliver(ctx, job) })
}

// lifetimeDays is the invite lifetime in whole days, rounded up, as the
// email states it.
func lifetimeDays(d time.Duration) int {
	day := 24 * time.Hour
	return max(1, int((d+day-1)/day))
}

// deliver looks up whether the address has an account, after the request
// has been answered, and sends the invite's link, or a short note without a
// link when it has one: an account belongs to one household, so there is
// nothing to do, and such an invite can never be used.
func (s *MembershipService) deliver(ctx context.Context, job inviteDelivery) {
	ctx = observability.WithRequestID(ctx, job.requestID)
	used, err := s.mail.hasAccount(ctx, job.email)
	if err == nil {
		// The SMTP sender applies its configured timeout from this point.
		err = s.mail.sender.Send(ctx, s.message(job, used))
	}
	log := observability.FromContext(ctx)
	switch {
	case errors.Is(err, context.Canceled):
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "invite delivery failed", observability.Err(err))
	default:
		log.LogAttrs(ctx, slog.LevelInfo, "invite email sent")
	}
}

// message is the invite email in the inviter's language. The names are
// household content: html/template escapes them in the HTML part.
func (s *MembershipService) message(job inviteDelivery, used bool) mail.Message {
	lang := i18n.Match(job.language)
	data := i18n.Data{"Name": job.name, "Inviter": job.inviter}
	m := mail.Message{To: job.email, Subject: i18n.Render(lang, i18n.MailInviteSubject, nil)}
	if used {
		m.Text = i18n.Render(lang, i18n.MailInviteExistingAccountBody, data)
		return m
	}
	m.Text = i18n.RenderPlural(lang, i18n.MailInviteBody, job.days, data)
	m.Link = s.mail.origin + "/join#token=" + job.token
	m.LinkText = i18n.Render(lang, i18n.MailInviteLink, nil)
	return m
}

// Accept joins the household of the invite whose token is given: in one
// transaction it uses the invite up and creates the member (the invite's
// name, the first free colour, language, not the owner), their credentials
// (the invite's address) and a session. Every unusable link, and a link whose
// address has meanwhile got an account, gets ErrInviteLink. A request
// presenting an active session gets ErrInviteSignedIn and changes nothing.
func (s *MembershipService) Accept(ctx context.Context, token, password, language string, client Client) (SignedIn, error) {
	if _, signedIn := auth.From(ctx); signedIn {
		return SignedIn{}, ErrInviteSignedIn
	}
	a := s.accounts
	limits := networkLimits(LimitAcceptInvite, client, confirmationAddressTries, confirmationNetworkTries, confirmationAttemptWindow)
	if err := a.checkLimits(ctx, LimitAcceptInvite, limits); err != nil {
		return SignedIn{}, err
	}
	hash, ok := sessionTokenHash(token)
	if !ok {
		return SignedIn{}, ErrInviteLink
	}
	var invite store.Invite
	err := a.IdentityTx.Do(lookup.WithInvite(ctx, hash), func(ctx context.Context) error {
		var err error
		invite, err = s.invites.FindByToken(ctx, hash)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return SignedIn{}, ErrInviteLink
	}
	if err != nil {
		return SignedIn{}, err
	}
	if !a.now().Before(invite.ExpiresAt) {
		return SignedIn{}, ErrInviteLink
	}
	// Only a known, live token can add a counter.
	perToken := confirmationLimit{rateLimitKey(limitAcceptInviteToken, string(hash)), confirmationTokenAttempts, confirmationAttemptWindow}
	if err := a.checkLimits(ctx, LimitAcceptInvite, []confirmationLimit{perToken}); err != nil {
		return SignedIn{}, err
	}
	if err := checkNewPassword(password); err != nil {
		return SignedIn{}, err
	}
	release, err := a.admit(ctx, LimitAcceptInvite, client.Address)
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
	memberID, err := uuid.NewV7()
	if err != nil {
		return SignedIn{}, fmt.Errorf("member id: %w", err)
	}
	now := a.now()
	var me Me
	var owner uuid.UUID
	err = a.HouseholdTx.Do(tenant.With(ctx, invite.HouseholdID), func(ctx context.Context) error {
		if err := a.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		if err := s.invites.Claim(ctx, invite.ID, hash, now); errors.Is(err, store.ErrNotFound) {
			return ErrInviteLink
		} else if err != nil {
			return err
		}
		members, err := a.Members.List(ctx)
		if err != nil {
			return err
		}
		colour, ok := freeColour(members)
		if !ok {
			return errNoFreeColour
		}
		for _, m := range members {
			if m.Owner {
				owner = m.ID
			}
		}
		m, err := a.Members.Create(ctx, store.NewMember{
			ID: memberID, Name: invite.Name, Colour: colour, Language: supportedLanguage(language), CreatedAt: now,
		})
		if err != nil {
			return err
		}
		err = a.Credentials.Create(ctx, store.Credential{MemberID: memberID, Email: invite.Email, PasswordHash: passwordHash}, now)
		if errors.Is(err, store.ErrEmailInUse) {
			return ErrInviteLink
		} else if err != nil {
			return err
		}
		if err := a.Sessions.Create(ctx, store.Session{
			TokenHash: sessionHash, MemberID: memberID, CreatedAt: now, LastUsedAt: now, ExpiresAt: now.Add(SessionLifetime),
		}); err != nil {
			return err
		}
		h, err := a.Households.Get(ctx)
		if err != nil {
			return err
		}
		me = Me{Member: m, Email: invite.Email, Household: h}
		return nil
	})
	if err != nil {
		return SignedIn{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member joined",
		slog.String(observability.KeyHouseholdID, invite.HouseholdID.String()), slog.String(observability.KeyMemberID, memberID.String()),
		slog.String(observability.KeyInviteID, invite.ID.String()))
	a.publish(ctx, events.ToHousehold(invite.HouseholdID), events.Message{Type: events.TypeMembersChanged})
	a.publish(ctx, events.ToMember(invite.HouseholdID, owner), events.Message{Type: events.TypeInvitesChanged})
	return SignedIn{Me: me, Token: sessionToken}, nil
}

// errNoFreeColour: a household with every colour taken was asked to take
// one more member. The ceiling on members and invites together makes it
// impossible.
var errNoFreeColour = errors.New("every colour marker of the household is taken")

// freeColour is the first colour, in MemberColours order, no member has.
func freeColour(members []store.Member) (string, bool) {
	for _, c := range MemberColours {
		if !slices.ContainsFunc(members, func(m store.Member) bool { return m.Colour == c }) {
			return c, true
		}
	}
	return "", false
}

// RemoveMember removes a member of the household, with their credentials
// and sessions; their tasks are left to nobody, and what they did stays
// recorded, naming nobody. Owner only; the owner cannot remove themselves.
// The locks follow the order of every change to tasks: the household's tasks
// lock, then the rows of the tasks that name the member, then the member's
// row. A write in the member's name that races the removal holds the
// member's row last, after the task's (TaskService.holdActor, and SignIn
// before it creates a session): it waits for the removal, then is refused,
// and writes nothing that names them. Every live connection of the member
// ends.
func (s *MembershipService) RemoveMember(ctx context.Context, memberID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	err := s.accounts.HouseholdTx.Do(ctx, func(ctx context.Context) error {
		owner, err := s.owner(ctx)
		if err != nil {
			return err
		}
		if memberID == owner.ID {
			return ErrOwnerCannotBeRemoved
		}
		if err := s.tasks.Lock(ctx); errors.Is(err, store.ErrTasksBusy) {
			return ErrTasksBusy
		} else if err != nil {
			return err
		}
		err = s.accounts.Members.Delete(ctx, memberID)
		if errors.Is(err, store.ErrNotFound) {
			return ErrMemberNotFound
		}
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member removed", slog.String(observability.KeyMemberID, memberID.String()))
	// Their sessions are gone: every window of theirs drops to sign-in now
	// rather than at its next check.
	s.accounts.publish(ctx, events.ToMember(id.HouseholdID, memberID), events.Message{Type: events.TypeSessionEnded})
	s.accounts.publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypeMembersChanged})
	s.accounts.publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypeTasksChanged})
	return nil
}
