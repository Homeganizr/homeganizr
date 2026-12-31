package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about who belongs to the household is refused. The handler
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

	// LimitInvites names the limits on invite emails (TooManyError.Limit).
	LimitInvites = "invites"
	// LimitAcceptInvite names the limits on joining with a link.
	LimitAcceptInvite = "accept_invite"

	// LimitInviteDaily names the refusal that is not a short wait
	// (TooManyError.Limit): the household's day.
	LimitInviteDaily = "invite_daily"

	inviteMailWindow        = time.Hour
	inviteMailDay           = 24 * time.Hour
	inviteRecipientCooldown = time.Minute

	// DefaultHouseholdDailyMailLimit is the default of
	// invites.household-daily-mail-limit.
	DefaultHouseholdDailyMailLimit = 30
)

// MembershipConfig is what the operator decides about invites.
type MembershipConfig struct {
	// InviteLifetime is how long an invite's link works after it was sent.
	InviteLifetime time.Duration
	// HouseholdMailLimit invite emails the household may send per hour.
	HouseholdMailLimit int
	// HouseholdDailyMailLimit invite emails the household may send in the 24
	// hours that start at its first message.
	HouseholdDailyMailLimit int
}

// MemberDelivery guards ordinary WebSocket writes while removal commits.
type MemberDelivery interface {
	PauseMemberDelivery(ctx context.Context, memberID uuid.UUID) (finish func(disconnect bool), err error)
}

const removalConfirmationTimeout = 2 * time.Second

// MembershipService manages who belongs to the household: the owner invites,
// sends again, withdraws and removes; a person joins with the emailed link.
// Invite emails have a delivery queue of their own.
type MembershipService struct {
	accounts *AccountService
	mail     *MailQueue
	origin   string
	invites  store.InviteRepository
	delivery MemberDelivery
	// tasks is the tasks lock, taken before a member's row when
	// a member is removed (store.TaskRepository's Lock).
	tasks TasksLock
	cfg   MembershipConfig
	// mails counts the invite emails, and joins the tries at joining with a
	// link. They are apart, so that no flood of strangers makes room at the
	// expense of the emails counted.
	mails, joins *requestLimiter
}

// NewMembershipService returns the service. mail is the invite
// emails' own delivery queue, and origin the public web address their links
// open.
func NewMembershipService(accounts *AccountService, mail *MailQueue, origin string, invites store.InviteRepository, tasks TasksLock, delivery MemberDelivery, cfg MembershipConfig) *MembershipService {
	return &MembershipService{accounts: accounts, mail: mail, origin: origin, invites: invites, tasks: tasks, delivery: delivery, cfg: cfg,
		mails: newRequestLimiter(accounts.Limits, "invite_mail"), joins: newRequestLimiter(accounts.Limits, "joins")}
}

// owner returns the signed-in member, inside a transaction, when
// they own the household; ErrNotOwner otherwise.
func (s *MembershipService) owner(ctx context.Context) (store.Member, error) {
	return requireOwner(ctx, s.accounts.Members)
}

// requireOwner returns the signed-in member, inside a transaction,
// when they own the household; ErrNotOwner otherwise. Every owner-only
// operation goes through it.
func requireOwner(ctx context.Context, members store.MemberRepository) (store.Member, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Member{}, errNotSignedIn
	}
	m, err := members.Get(ctx, id.MemberID)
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

// holdOwner refuses with ErrNotOwner when the member is not the owner any more,
// and otherwise keeps them the owner until the transaction ends. requireOwner
// alone does not: a handover can end between it and the write.
func holdOwner(ctx context.Context, members store.MemberRepository, id uuid.UUID) error {
	err := members.HoldOwner(ctx, id)
	if errors.Is(err, store.ErrNotFound) {
		return ErrNotOwner
	}
	return err
}

// currentOwner is the household's owner at this moment, inside a transaction:
// the one to tell of a change of the invites. It can be another member than the
// one who sent an invite.
func (s *MembershipService) currentOwner(ctx context.Context) (uuid.UUID, error) {
	members, err := s.accounts.Members.List(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	for _, m := range members {
		if m.Owner {
			return m.ID, nil
		}
	}
	return uuid.Nil, nil
}

// inviterEmail is the owner's sign-in address, which the invite email names:
// the one typed at the first run by the person who held the setup code. No
// email has confirmed it. It is named rather than the owner's name because it
// is an address, not free text. Inside a transaction.
func (s *MembershipService) inviterEmail(ctx context.Context, owner store.Member) (string, error) {
	c, err := s.accounts.Credentials.GetByMember(ctx, owner.ID)
	if err != nil {
		return "", err
	}
	return c.Email, nil
}

// ListInvites returns the household's waiting invites, the oldest first,
// expired ones included. Owner only.
func (s *MembershipService) ListInvites(ctx context.Context) ([]store.Invite, error) {
	var invites []store.Invite
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		if _, err := s.owner(ctx); err != nil {
			return err
		}
		var err error
		invites, err = s.invites.List(ctx)
		return err
	})
	return invites, err
}

// Invite stores a waiting invite for name and email and hands its email to the
// delivery worker. Owner only, and only with the owner's own password
// (ErrWrongPassword, *TooManyError while the device waits: nothing is stored or
// sent). The answer, and the work done before it, are the same whether or not
// the address has an account: only the worker looks, after the answer, and
// sends either the link or a short note without one.
func (s *MembershipService) Invite(ctx context.Context, name, email, password string) (store.Invite, error) {
	var inviter store.Member
	var from string
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if inviter, err = s.owner(ctx); err != nil {
			return err
		}
		from, err = s.inviterEmail(ctx, inviter)
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	name, err = cleanPersonName(name)
	if err != nil {
		return store.Invite{}, err
	}
	email, err = StoredEmail(email)
	if err != nil {
		return store.Invite{}, err
	}
	// The owner's own password, asked again (ConfirmPassword): the invited
	// person becomes a member for good, which a copy of the owner's sign-in
	// alone must not be enough to do. Before any effect of the invite; the
	// last transaction below still holds the whole of it to the session.
	if err := s.accounts.ConfirmPassword(ctx, password); err != nil {
		return store.Invite{}, err
	}
	// The refusals the owner's own list explains come first, so that they
	// cost no invite email from the household's allowance. They are checked
	// again under the members lock below.
	if err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error { return s.room(ctx, email) }); err != nil {
		return store.Invite{}, err
	}

	slot, err := s.mail.reserve()
	if err != nil {
		return store.Invite{}, ErrInviteUnavailable
	}
	defer slot.release()
	// Counted only once the refusals that need nothing but the request are
	// past; a refusal after this point gives the count back.
	giveBack, err := s.countMail(ctx, email)
	if err != nil {
		return store.Invite{}, err
	}
	stored := false
	defer func() {
		if !stored {
			giveBack()
		}
	}()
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
	err = s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.accounts.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		// Again, under the lock that a handover takes: whoever was the owner
		// when the request came invites nobody once they are not.
		if _, err := s.owner(ctx); err != nil {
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
	stored = true
	s.send(ctx, slot, invite, token, hash, false, inviter, from)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member invited", slog.String(observability.KeyInviteID, invite.ID.String()))
	s.accounts.publish(ctx, events.ToMember(inviter.ID), events.Message{Type: events.TypeInvitesChanged})
	return invite, nil
}

// room refuses an invite the household has no room for (ErrHouseholdFull),
// or one for an address that already has a waiting invite
// (ErrAlreadyInvited). Inside a transaction. The count is one
// snapshot (InviteRepository.Headcount): outside the members lock, a join
// committing between a count of members and a count of invites would
// otherwise show a full household as having room.
func (s *MembershipService) room(ctx context.Context, email string) error {
	count, err := s.invites.Headcount(ctx, email)
	if err != nil {
		return err
	}
	if count.Invited {
		return ErrAlreadyInvited
	}
	if count.People >= MaxHouseholdPeople {
		return ErrHouseholdFull
	}
	return nil
}

// Resend gives a waiting invite a fresh link, which lasts the invite
// lifetime from now, and emails it again by the same rule as a new invite.
// Owner only. The link already sent keeps working until the mail server
// accepts the email that carries the new one; the worker then makes the new
// link the invite's only one (deliver), and when the mail is not accepted it
// forgets the new link, leaving the old one and its end as they were, and
// marks the invite as not delivered. The
// answer is the invite as it stands now, with the link in use and its own
// end: the new end shows in the list once the new link has taken its place.
func (s *MembershipService) Resend(ctx context.Context, inviteID uuid.UUID) (store.Invite, error) {
	if _, ok := auth.From(ctx); !ok {
		return store.Invite{}, errNotSignedIn
	}
	var inviter store.Member
	var from string
	var invite store.Invite
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if inviter, err = s.owner(ctx); err != nil {
			return err
		}
		if from, err = s.inviterEmail(ctx, inviter); err != nil {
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
	slot, err := s.mail.reserve()
	if err != nil {
		return store.Invite{}, ErrInviteUnavailable
	}
	defer slot.release()
	giveBack, err := s.countMail(ctx, invite.Email)
	if err != nil {
		return store.Invite{}, err
	}
	renewed := false
	defer func() {
		if !renewed {
			giveBack()
		}
	}()
	token, hash, err := newSessionToken()
	if err != nil {
		return store.Invite{}, err
	}
	now := s.accounts.now()
	err = s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		if err := holdOwner(ctx, s.accounts.Members, inviter.ID); err != nil {
			return err
		}
		var err error
		// Beside the link in use, which keeps working: the new one takes its
		// place once its email is accepted.
		invite, err = s.invites.Propose(ctx, inviteID, hash, now, now.Add(s.cfg.InviteLifetime))
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteNotFound
		}
		return err
	})
	if err != nil {
		return store.Invite{}, err
	}
	renewed = true
	s.send(ctx, slot, invite, token, hash, true, inviter, from)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "invite sent again", slog.String(observability.KeyInviteID, invite.ID.String()))
	// An email sent changes the list when the mail server accepts it: the
	// worker says so then (promotePending).
	return invite, nil
}

// Withdraw removes a waiting invite at once; its link stops working. Owner
// only.
func (s *MembershipService) Withdraw(ctx context.Context, inviteID uuid.UUID) error {
	var owner store.Member
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if owner, err = s.owner(ctx); err != nil {
			return err
		}
		err = s.invites.Delete(ctx, inviteID, owner.ID, s.accounts.now())
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteNotFound
		}
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "invite withdrawn", slog.String(observability.KeyInviteID, inviteID.String()))
	s.accounts.publish(ctx, events.ToMember(owner.ID), events.Message{Type: events.TypeInvitesChanged})
	return nil
}

// mailboxKey is the value one mailbox's emails are counted by: the
// stored form of the address (StoredEmail, which every caller has already
// applied) with the tag after the first plus sign of its local part cut off,
// so that kim+home@x and kim+work@x are one mailbox for counting mail, and
// with simple case folding (caseFold), so that "νικος@x" and "νικοσ@x" are
// one too. It serves only that count: the invite keeps the stored form
// whole, and "Already invited" compares it whole. A local part that is empty
// once cut (+tag@x) keeps its tag.
func mailboxKey(email string) string {
	email = caseFold(email)
	local, domain, ok := strings.Cut(email, "@")
	if !ok {
		return email
	}
	base, _, _ := strings.Cut(local, "+")
	if base == "" {
		return email
	}
	return base + "@" + domain
}

// countMail counts one invite email to email, for an invite and for sending
// one again alike: one a minute to a mailbox (spellings that differ by a plus
// tag are one mailbox), HouseholdMailLimit in an hour, and
// HouseholdDailyMailLimit in the 24 hours that start at the day's first.
// Beyond one of them it returns a *TooManyError and counts nothing. It runs
// before anything looks the address up. A request refused after it calls
// giveBack: the counts are then as if it had not come.
func (s *MembershipService) countMail(ctx context.Context, email string) (giveBack func(), err error) {
	return s.mails.count(ctx, s.accounts.now(),
		requestLimit{name: LimitInvites, per: perMailbox, value: mailboxKey(email), max: 1, window: inviteRecipientCooldown},
		requestLimit{name: LimitInvites, per: perHousehold, max: s.cfg.HouseholdMailLimit, window: inviteMailWindow},
		requestLimit{name: LimitInviteDaily, per: perHousehold, max: s.cfg.HouseholdDailyMailLimit, window: inviteMailDay},
	)
}

// inviteDelivery is one invite email to send: no password, no name, and the
// owner's sign-in address only to write it into the email.
type inviteDelivery struct {
	email, token, inviter, language, requestID string
	days                                       int
	// hash is the hash of the link the email carries. resend: the invite is
	// sent again, so that link is only the invite's pending one: the worker
	// makes it the invite's link once the email is accepted, or forgets it
	// and marks the invite when it is not. A first invite's link is the
	// invite's from the start, and its delivery changes nothing.
	hash   []byte
	resend bool
	// invite says which invite that is.
	invite uuid.UUID
}

// send hands the invite's email to the queue. from is the owner's
// sign-in address; hash is the hash of the link the email carries; resend
// says that the invite is sent again.
func (s *MembershipService) send(ctx context.Context, slot *mailSlot, invite store.Invite, token string, hash []byte, resend bool, inviter store.Member, from string) {
	job := inviteDelivery{
		email: invite.Email, token: token, inviter: from, language: inviter.Language,
		requestID: observability.RequestIDFrom(ctx), days: lifetimeDays(s.cfg.InviteLifetime),
		hash: hash, resend: resend, invite: invite.ID,
	}
	slot.send(mailJob{
		run:  func(ctx context.Context) { s.deliver(ctx, job) },
		drop: func(ctx context.Context) { s.drop(ctx, job) },
	})
}

// lifetimeDays is the invite lifetime in whole days, rounded up, as the
// email states it.
func lifetimeDays(d time.Duration) int {
	day := 24 * time.Hour
	return max(1, int((d+day-1)/day))
}

// deliver looks up whether the address has an account, after the request
// has been answered, and sends the invite's link, or a short note without a
// link when it has one: there is then nothing to do, and such an invite can
// never be used.
//
// For an invite sent again, the mail server accepting the email is what
// counts: accepted, the new link replaces the old one and the delivery mark
// is cleared; when Send does not return without an error (the server refused
// it, the send timed out, the worker is stopping, the address could not be
// looked up, the delivery panicked), the new link is forgotten, the old one
// keeps working with its own end, and the invite is marked as not delivered,
// if this is still its latest send. An address with an account is no
// different here: the note it gets is accepted or not like any other mail, so
// that nothing tells the owner whether an address has an account. Such an
// invite can never be joined whichever link it holds, because joining checks
// the address.
//
// A first invite is never marked, whatever becomes of its email.
//
// An invite sent again that still waits in the queue when the worker stops is
// recorded as not accepted too (drop). A process that is killed records
// nothing: its waiting and unfinished emails are lost, and their invites stay
// unmarked.
func (s *MembershipService) deliver(ctx context.Context, job inviteDelivery) {
	ctx = observability.WithRequestID(ctx, job.requestID)
	err := errDeliveryPanicked
	observability.Guard(ctx, func() { err = s.sendInvite(ctx, job) })
	log := observability.FromContext(ctx)
	switch {
	case !job.resend:
		// A first invite's email changes nothing, accepted or not.
	case err != nil:
		s.recordFailure(ctx, job)
	default:
		s.promotePending(ctx, job)
	}
	switch {
	case errors.Is(err, context.Canceled):
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "invite delivery failed", observability.Err(err))
	default:
		log.LogAttrs(ctx, slog.LevelInfo, "invite email sent")
	}
}

// drop logs an email the stopping worker will not send and, for an invite
// sent again, records what a refused one records. ctx carries the bound of the whole drain.
func (s *MembershipService) drop(ctx context.Context, job inviteDelivery) {
	ctx = observability.WithRequestID(ctx, job.requestID)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "invite email not sent: the mail queue is stopping",
		slog.String(observability.KeyInviteID, job.invite.String()))
	if job.resend {
		s.markFailed(ctx, job)
	}
}

// errDeliveryPanicked: sending an invite's email panicked.
var errDeliveryPanicked = errors.New("sending the invite email panicked")

// sendInvite looks the address up and hands the email to the mail server.
func (s *MembershipService) sendInvite(ctx context.Context, job inviteDelivery) error {
	used, err := s.hasAccount(ctx, job.email)
	if err != nil {
		return err
	}
	return s.mail.deliver(ctx, s.message(job, used))
}

// hasAccount tells the worker whether an address already belongs to a member.
// The lookup has its own bounded budget, so the send that follows has the
// whole of its own.
func (s *MembershipService) hasAccount(ctx context.Context, email string) (bool, error) {
	ctx, cancel := context.WithTimeout(ctx, mailLookupTimeout)
	defer cancel()
	a := s.accounts
	var used bool
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		_, err := a.Credentials.FindByEmail(ctx, email)
		used = err == nil
		if errors.Is(err, store.ErrNotFound) {
			return nil
		}
		return err
	})
	return used, err
}

// inviteCleanupTimeout bounds the work the worker does once the mail server
// has answered, which runs even when the worker is stopping.
const inviteCleanupTimeout = 5 * time.Second

// Retiring the earlier link is retried a few times, as the mail server has
// already accepted the email: a short failure of the database must not
// leave both links working. The whole effort has its own bound.
const (
	invitePromoteAttempts = 4
	// invitePromoteTimeout is short so that a hung database cannot hold the
	// mail worker, and with it a shutdown that waits for the worker, for
	// long.
	invitePromoteTimeout = 5 * time.Second
	// invitePromoteBackoff is the wait after the first failed attempt; each
	// further wait doubles.
	invitePromoteBackoff = 100 * time.Millisecond
)

// promotePending makes the pending link of job the invite's link, now that
// the mail server has accepted its email, and tells the owner's windows. It
// does nothing when that link is no longer the pending one. It tries a few
// times with a growing pause, on a context that a worker stopping does not
// cancel, bounded by invitePromoteTimeout. When every attempt fails it logs
// at Error, with no token or hash: both links then keep working until the
// old one runs out or a new send replaces the pending one, and a claim by
// either deletes the invite, so they are never both accepted.
func (s *MembershipService) promotePending(ctx context.Context, job inviteDelivery) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), invitePromoteTimeout)
	defer cancel()
	var promoted bool
	var owner uuid.UUID
	var err error
	wait := invitePromoteBackoff
	for attempt := 1; ; attempt++ {
		err = s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
			var err error
			if promoted, err = s.invites.Promote(ctx, job.invite, job.hash); err != nil {
				return err
			}
			owner, err = s.currentOwner(ctx)
			return err
		})
		if err == nil || attempt == invitePromoteAttempts {
			break
		}
		timer := time.NewTimer(wait)
		select {
		case <-ctx.Done():
			timer.Stop()
			err = ctx.Err()
		case <-timer.C:
			wait *= 2
			continue
		}
		break
	}
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "earlier invite link not retired",
			slog.String(observability.KeyInviteID, job.invite.String()), observability.Err(err))
		return
	}
	if promoted {
		s.accounts.publish(ctx, events.ToMember(owner), events.Message{Type: events.TypeInvitesChanged})
	}
}

// recordFailure is markFailed for the delivery in progress: it runs even
// when the worker is stopping, within inviteCleanupTimeout.
func (s *MembershipService) recordFailure(ctx context.Context, job inviteDelivery) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), inviteCleanupTimeout)
	defer cancel()
	s.markFailed(ctx, job)
}

// markFailed records that the email of job, an invite sent again, was not
// accepted: it forgets the pending link (the link already sent was never
// touched) and marks the invite. Nothing changes when a later send has taken
// job's place. The owner's windows are told when the mark changes. A failure
// to record is logged at Warn (the invite then stays unmarked, and a pending
// link nobody holds stays until the next send replaces it).
func (s *MembershipService) markFailed(ctx context.Context, job inviteDelivery) {
	var marked bool
	var owner uuid.UUID
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if marked, err = s.invites.FailResend(ctx, job.invite, job.hash); err != nil {
			return err
		}
		owner, err = s.currentOwner(ctx)
		return err
	})
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "invite delivery failure not recorded",
			slog.String(observability.KeyInviteID, job.invite.String()), observability.Err(err))
		return
	}
	if marked {
		s.accounts.publish(ctx, events.ToMember(owner), events.Message{Type: events.TypeInvitesChanged})
	}
}

// message is the invite email in the inviter's language. It carries no
// free text of the sender: the inviter is named by their sign-in address
// (inviterEmail), and the invited person by no name at all.
// html/template escapes the address in the HTML part.
func (s *MembershipService) message(job inviteDelivery, used bool) mail.Message {
	lang := i18n.Match(job.language)
	data := i18n.Data{"Inviter": job.inviter}
	m := mail.Message{To: job.email, Subject: i18n.Render(lang, i18n.MailInviteSubject, nil)}
	if used {
		m.Text = i18n.Render(lang, i18n.MailInviteExistingAccountBody, data)
		return m
	}
	m.Text = i18n.RenderPlural(lang, i18n.MailInviteBody, job.days, data)
	m.Link = s.origin + "/join#token=" + job.token
	m.LinkText, m.LinkLine = linkLine(lang, i18n.MailInviteLink, m.Link)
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
	if _, err := s.joins.count(ctx, a.now(), clientLimits(LimitAcceptInvite, client, linkAddressTries, linkNetworkTries, linkAttemptWindow)...); err != nil {
		return SignedIn{}, err
	}
	hash, ok := sessionTokenHash(token)
	if !ok {
		return SignedIn{}, ErrInviteLink
	}
	var invite store.Invite
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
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
	// Only a known, live link is counted.
	if _, err := s.joins.count(ctx, a.now(), linkLimit(LimitAcceptInvite, hash)); err != nil {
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
	var (
		me    Me
		owner uuid.UUID
		grant deviceGrant
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		expires, err := s.invites.Use(ctx, invite.ID, hash)
		if errors.Is(err, store.ErrNotFound) {
			return ErrInviteLink
		} else if err != nil {
			return err
		}
		// Judged now: the wait for the members lock can be long.
		if !a.now().Before(expires) {
			return ErrInviteLink
		}
		// The household's row, before the member is inserted: a change of the
		// time zone waits for this join, and its trigger then adds one to the
		// new member's version too. Lock order: the members lock, the
		// invite, the household's row, then the rows this join inserts.
		if err := a.Households.HoldShared(ctx); err != nil {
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
		_, err = a.Members.Create(ctx, store.NewMember{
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
		if grant, err = a.startSession(ctx, memberID, sessionHash, now, nil); err != nil {
			return err
		}
		// The member and the household in one statement, so the version names
		// the one state that is shown.
		m, h, err := a.Members.GetWithHousehold(ctx, memberID)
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
		slog.String(observability.KeyMemberID, memberID.String()),
		slog.String(observability.KeyInviteID, invite.ID.String()))
	a.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeMembersChanged})
	a.publish(ctx, events.ToMember(owner), events.Message{Type: events.TypeInvitesChanged})
	a.sessionStarted(ctx, memberID, grant)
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

// RemoveMember removes another member, for the owner (remove). Owner only; the
// owner cannot remove themselves.
func (s *MembershipService) RemoveMember(ctx context.Context, memberID uuid.UUID) error {
	return s.remove(ctx, memberID, removal{
		begin: func(ctx context.Context) (uuid.UUID, error) {
			owner, err := s.owner(ctx)
			if err == nil && memberID == owner.ID {
				err = ErrOwnerCannotBeRemoved
			}
			return owner.ID, err
		},
		refused: func(ctx context.Context) error {
			// The household can have another owner by now.
			if _, err := s.owner(ctx); err != nil {
				return err
			}
			return ErrMemberNotFound
		},
	})
}

// removal is what differs between the owner removing a member and a member
// deleting their own account. Each function runs inside the transaction.
type removal struct {
	// begin runs first and says who acts.
	begin func(ctx context.Context) (actor uuid.UUID, err error)
	// held, unless nil, runs under the tasks lock, before anything changes.
	held func(ctx context.Context) error
	// refused says why the member was not there to remove, or the actor was not
	// allowed to.
	refused func(ctx context.Context) error
}

// remove erases a member with their credentials, sessions and tokens, and
// leaves their tasks to nobody. What they did stays recorded, naming nobody. It is the one way out of the household, whoever
// acts.
// The locks follow the order of every change to tasks: the tasks lock,
// then the rows of the tasks given to the member, then the member's row. A
// write in the member's name that races the removal holds the
// member's row last, after the task's (TaskService.holdActor, and SignIn
// before it creates a session): it waits for the removal, then is refused,
// and writes nothing that names them. Every live connection of the member
// ends.
func (s *MembershipService) remove(ctx context.Context, memberID uuid.UUID, r removal) error {
	var finish func(disconnect bool)
	disconnect := false
	var uninvited bool // an invite waited at their address, and went with them
	var owner uuid.UUID
	defer func() {
		if finish != nil {
			finish(disconnect)
		}
	}()
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		actor, err := r.begin(ctx)
		if err != nil {
			return err
		}
		if err := s.tasks.Lock(ctx); errors.Is(err, store.ErrTasksBusy) {
			return ErrTasksBusy
		} else if err != nil {
			return err
		}
		if r.held != nil {
			if err := r.held(ctx); err != nil {
				return err
			}
		}
		if uninvited, err = s.invitedToo(ctx, memberID); err != nil {
			return err
		}
		err = s.accounts.Members.Delete(ctx, memberID, actor, s.accounts.now())
		if errors.Is(err, store.ErrNotFound) {
			return r.refused(ctx)
		}
		if err != nil {
			return err
		}
		if owner, err = s.currentOwner(ctx); err != nil {
			return err
		}
		// DB changes remain invisible while we drain ordinary writes.
		// Keep the gate through transaction completion and terminal publish.
		finish, err = s.delivery.PauseMemberDelivery(ctx, memberID)
		return err
	})
	if finish != nil && errors.Is(err, store.ErrCommitOutcomeUnknown) {
		removed, checkErr := s.confirmMemberRemoval(ctx, memberID)
		if checkErr != nil {
			disconnect = true
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "member removal could not be confirmed",
				slog.String(observability.KeyMemberID, memberID.String()), observability.Err(checkErr))
		}
		if removed {
			err = nil
		}
	}
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member removed", slog.String(observability.KeyMemberID, memberID.String()))
	// Their sessions are gone: every window of theirs drops to sign-in now
	// rather than at its next check.
	s.accounts.publish(ctx, events.ToMember(memberID), events.Message{Type: events.TypeSessionEnded})
	s.accounts.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeMembersChanged})
	s.accounts.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeTasksChanged})
	if uninvited {
		s.accounts.publish(ctx, events.ToMember(owner), events.Message{Type: events.TypeInvitesChanged})
	}
	return nil
}

// invitedToo says, inside a transaction, whether an invite waits at the address
// of the member. There can be one: whoever invites is not told that the address
// has an account. False when the member is not there.
func (s *MembershipService) invitedToo(ctx context.Context, memberID uuid.UUID) (bool, error) {
	credential, err := s.accounts.Credentials.GetByMember(ctx, memberID)
	if errors.Is(err, store.ErrNotFound) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	count, err := s.invites.Headcount(ctx, credential.Email)
	return count.Invited, err
}

func (s *MembershipService) confirmMemberRemoval(ctx context.Context, memberID uuid.UUID) (bool, error) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), removalConfirmationTimeout)
	defer cancel()
	var removed bool
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		// The original transaction held this lock through completion. The
		// subsequent READ COMMITTED statement sees the settled member row.
		if err := s.tasks.Lock(ctx); err != nil {
			return err
		}
		_, err := s.accounts.Members.Get(ctx, memberID)
		if errors.Is(err, store.ErrNotFound) {
			removed = true
			return nil
		}
		return err
	})
	return err == nil && removed, err
}
