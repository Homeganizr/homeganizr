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

// Why a request about a change of email is refused.
var (
	// ErrEmailUnchanged: the new email is the one the member has.
	ErrEmailUnchanged = errors.New("the new email is the member's own already")
	// ErrEmailChangeLink: the link is unknown, used, replaced, cancelled or
	// too old, or its address can no longer be used.
	ErrEmailChangeLink = errors.New("the email change link is unusable")
)

// The limits on asking for a change of email. The link goes to an address that
// nobody has confirmed yet, so they are those of the reset emails and of the
// invites together: for each member, for each mailbox (mailboxKey) whoever
// asks, and for the household. The tries at a link are limited as for the
// other emailed links (linkLimit).
const (
	LimitEmailChange           = "email_change"
	LimitEmailChangeLink       = "email_change_link"
	emailChangeHourlyMax       = 5
	emailChangeDailyMax        = 20
	emailChangeHouseHourlyMax  = 20
	emailChangeHouseDailyMax   = 30
	emailChangeMailboxCooldown = time.Minute
	emailChangeHourWindow      = time.Hour
	emailChangeDayWindow       = 24 * time.Hour
)

// RequestEmailChange stores a change of the signed-in member's email to email,
// in place of an earlier one, given their password. Nothing changes until the
// link sent to the new address is confirmed (ConfirmEmailChange). The answer, and
// the work done before it, are the same whether or not the address can be used:
// only the mail worker looks, after the answer (deliverEmailChange). What the
// member is told is what they typed.
func (s *OwnAccountService) RequestEmailChange(ctx context.Context, password, email string) (store.EmailChange, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.EmailChange{}, errNotSignedIn
	}
	email, err := StoredEmail(email)
	if err != nil {
		return store.EmailChange{}, err
	}
	a := s.accounts
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return store.EmailChange{}, err
	}
	if email == confirmed.credential.Email {
		return store.EmailChange{}, ErrEmailUnchanged
	}
	slot, err := s.mail.reserve()
	if err != nil {
		return store.EmailChange{}, ErrAccountMailUnavailable
	}
	defer slot.release()
	member := id.MemberID.String()
	giveBack, err := s.changes.count(ctx, a.now(),
		requestLimit{name: LimitEmailChange, per: perMember, value: member, max: emailChangeHourlyMax, window: emailChangeHourWindow},
		requestLimit{name: LimitEmailChange, per: perMember, value: member, max: emailChangeDailyMax, window: emailChangeDayWindow},
		requestLimit{name: LimitEmailChange, per: perMailbox, value: mailboxKey(email), max: 1, window: emailChangeMailboxCooldown},
		requestLimit{name: LimitEmailChange, per: perHousehold, max: emailChangeHouseHourlyMax, window: emailChangeHourWindow},
		requestLimit{name: LimitEmailChange, per: perHousehold, max: emailChangeHouseDailyMax, window: emailChangeDayWindow},
	)
	if err != nil {
		return store.EmailChange{}, err
	}
	stored := false
	defer func() {
		if !stored {
			giveBack()
		}
	}()
	token, hash, err := newSessionToken()
	if err != nil {
		return store.EmailChange{}, err
	}
	now := a.now()
	change := store.EmailChange{MemberID: id.MemberID, Email: email, ExpiresAt: now.Add(s.lifetime)}
	job := emailChangeDelivery{change: change, token: token, hash: hash, requestID: observability.RequestIDFrom(ctx)}
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.holdConfirmed(ctx, confirmed.credential); err != nil {
			return err
		}
		if err := a.EmailChanges.Put(ctx, change, hash, now); err != nil {
			return err
		}
		var err error
		job.current, job.language, err = s.addressOf(ctx, id.MemberID)
		return err
	})
	if err != nil {
		return store.EmailChange{}, err
	}
	stored = true
	slot.send(mailJob{
		run:  func(ctx context.Context) { s.deliverEmailChange(ctx, job) },
		drop: s.dropped(job.requestID, id.MemberID),
	})
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "email change asked for", memberAttr(id.MemberID))
	a.publish(ctx, events.ToMember(id.MemberID), events.Message{Type: events.TypeEmailChangeChanged})
	return change, nil
}

// emailChangeDelivery is the two emails of a request: the note to the current
// address and the link to the new one.
type emailChangeDelivery struct {
	change                              store.EmailChange
	token, current, language, requestID string
	hash                                []byte
}

// deliverEmailChange runs in a mail worker, after the request was answered.
// The current address is told first, whatever becomes of the rest. The new
// address gets the link only when it can be used: like an address without an
// account that a reset link is asked for, one that belongs to a member or has
// a waiting invite gets nothing. The change waits all the same, until it runs
// out, so that nothing the member can see says so; for the same reason a failed
// send leaves it as it is. The log has one line for the whole of it, the same
// in every case but a failure.
func (s *OwnAccountService) deliverEmailChange(ctx context.Context, job emailChangeDelivery) {
	ctx = observability.WithRequestID(ctx, job.requestID)
	member := job.change.MemberID
	noteErr := s.mail.deliver(ctx, noteMessage(job.current, job.language, i18n.MailEmailChangeAskedSubject, i18n.MailEmailChangeAskedBody))
	usable, err := s.stillWanted(ctx, job)
	if err == nil && usable {
		err = s.mail.deliver(ctx, s.linkMessage(job))
	}
	s.logSent(ctx, member, errors.Join(noteErr, err))
}

// stillWanted tells the worker whether the link is still the member's (not
// replaced, cancelled or ended meanwhile) and whether its address can be used.
// The lookup has its own bounded budget.
func (s *OwnAccountService) stillWanted(ctx context.Context, job emailChangeDelivery) (bool, error) {
	ctx, cancel := context.WithTimeout(ctx, mailLookupTimeout)
	defer cancel()
	var usable bool
	err := s.accounts.Tx.Do(ctx, func(ctx context.Context) error {
		if _, err := s.accounts.EmailChanges.FindByToken(ctx, job.hash); err != nil {
			return err
		}
		var err error
		usable, err = s.addressFree(ctx, job.change.Email)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return false, nil
	}
	return usable, err
}

// addressFree tells whether email belongs to no member and has no waiting
// invite, inside a transaction. Under the members lock the answer holds until
// commit: a join, an invite and a confirmed change of email all take it.
func (s *OwnAccountService) addressFree(ctx context.Context, email string) (bool, error) {
	_, err := s.accounts.Credentials.FindByEmail(ctx, email)
	if err == nil {
		return false, nil
	}
	if !errors.Is(err, store.ErrNotFound) {
		return false, err
	}
	count, err := s.invites.Headcount(ctx, email)
	return !count.Invited, err
}

// linkMessage is the email to the new address, in the member's language. It
// carries no text anyone typed and names nobody.
func (s *OwnAccountService) linkMessage(job emailChangeDelivery) mail.Message {
	lang := i18n.Match(job.language)
	body, count := i18n.MailEmailConfirmBodyMinutes, int(s.lifetime/time.Minute)
	if s.lifetime%time.Hour == 0 {
		body, count = i18n.MailEmailConfirmBodyHours, int(s.lifetime/time.Hour)
	}
	link := s.origin + "/confirm-email#token=" + job.token
	label, line := linkLine(lang, i18n.MailEmailConfirmLink, link)
	return mail.Message{
		To: job.change.Email, Subject: i18n.Render(lang, i18n.MailEmailConfirmSubject, nil),
		Text: i18n.RenderPlural(lang, body, count, nil), Link: link, LinkText: label, LinkLine: line,
	}
}

// EmailChange returns the signed-in member's waiting change of email, or false
// when none waits.
func (s *OwnAccountService) EmailChange(ctx context.Context) (store.EmailChange, bool, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.EmailChange{}, false, errNotSignedIn
	}
	a := s.accounts
	var change store.EmailChange
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		change, err = a.EmailChanges.Get(ctx, id.MemberID)
		if errors.Is(err, store.ErrNotFound) {
			return nil
		}
		return err
	})
	if err != nil || change.MemberID == uuid.Nil || !a.now().Before(change.ExpiresAt) {
		return store.EmailChange{}, false, err
	}
	return change, true, nil
}

// CancelEmailChange ends the signed-in member's waiting change of email, if
// there is one: its link stops working.
func (s *OwnAccountService) CancelEmailChange(ctx context.Context) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	a := s.accounts
	var cancelled bool
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.HoldExclusive(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		var err error
		cancelled, err = a.EmailChanges.Delete(ctx, id.MemberID)
		return err
	})
	if err != nil || !cancelled {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "email change cancelled", memberAttr(id.MemberID))
	a.publish(ctx, events.ToMember(id.MemberID), events.Message{Type: events.TypeEmailChangeChanged})
	return nil
}

// ConfirmEmailChange uses the link whose token is given, with the member's
// current password: the member's email becomes the address the link was sent
// to, and their password reset links end, in one transaction. The link alone
// changes nothing: a mistyped address belongs to a stranger, who could then
// ask for a password reset. A wrong password (ErrWrongPassword) is counted as
// a wrong try at signing in as that member from there, in the same counts, and
// the link stays usable. Sessions, devices and access tokens stay, and nobody is
// signed in. Whether the address can be used is judged again under the members
// lock, which an invite, a join and another such change take: ErrEmailChangeLink
// when it cannot, as for every unusable link, and nothing changes. The earlier
// address is told by an email with no link.
func (s *OwnAccountService) ConfirmEmailChange(ctx context.Context, token, password string, client Client) error {
	a := s.accounts
	if _, err := s.links.count(ctx, a.now(), clientLimits(LimitEmailChangeLink, client, linkAddressTries, linkNetworkTries, linkAttemptWindow)...); err != nil {
		return err
	}
	hash, ok := sessionTokenHash(token)
	if !ok {
		return ErrEmailChangeLink
	}
	var (
		change store.EmailChange
		cred   store.Credential
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if change, err = a.EmailChanges.FindByToken(ctx, hash); err != nil {
			return err
		}
		cred, err = a.Credentials.GetByMember(ctx, change.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) || (err == nil && !a.now().Before(change.ExpiresAt)) {
		return ErrEmailChangeLink
	}
	if err != nil {
		return err
	}
	// Only a known, live link is counted.
	if _, err := s.links.count(ctx, a.now(), linkLimit(LimitEmailChangeLink, hash)); err != nil {
		return err
	}
	if err := a.confirmAsAtSignIn(ctx, cred, password, client); err != nil {
		return err
	}
	// Reserved before anything changes: the earlier address is always told.
	slot, err := s.mail.reserve()
	if err != nil {
		return ErrAccountMailUnavailable
	}
	defer slot.release()
	now := a.now()
	var (
		me      Me
		earlier string
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		// The member's row next: a removal, a new password, a reset link being
		// made and another use of this link take turns with this. A new password
		// ends the change, so the one checked above is still the member's.
		if err := a.Members.HoldExclusive(ctx, change.MemberID); err != nil {
			return err
		}
		used, err := a.EmailChanges.Use(ctx, change.MemberID, hash)
		if err != nil {
			return err
		}
		// Judged now: the waits for the locks can be long.
		if !a.now().Before(used.ExpiresAt) {
			return ErrEmailChangeLink
		}
		free, err := s.addressFree(ctx, used.Email)
		if err != nil {
			return err
		}
		if !free {
			return ErrEmailChangeLink
		}
		if earlier, _, err = s.addressOf(ctx, change.MemberID); err != nil {
			return err
		}
		if err := a.Credentials.SetEmail(ctx, change.MemberID, used.Email, now); errors.Is(err, store.ErrEmailInUse) {
			return ErrEmailChangeLink
		} else if err != nil {
			return err
		}
		if err := a.PasswordResets.DeleteAllOf(ctx, change.MemberID); err != nil {
			return err
		}
		if err := a.Members.Advance(ctx, change.MemberID, now); err != nil {
			return err
		}
		me, err = a.load(ctx, change.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		return ErrEmailChangeLink
	}
	if err != nil {
		return err
	}
	s.note(ctx, slot, change.MemberID, earlier, me.Member.Language, i18n.MailEmailChangedSubject, i18n.MailEmailChangedBody)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "email changed", memberAttr(change.MemberID))
	a.publish(ctx, events.ToMember(change.MemberID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	a.publish(ctx, events.ToMember(change.MemberID), events.Message{Type: events.TypeEmailChangeChanged})
	return nil
}
