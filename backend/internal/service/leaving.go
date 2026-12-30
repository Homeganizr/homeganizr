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
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a member cannot delete their account, or hand the household over.
var (
	// ErrOwnerMustHandOver: the owner, while other members remain.
	ErrOwnerMustHandOver = errors.New("the owner makes another member the owner before deleting their account")
	// ErrLastMember: the household is not erased from the app.
	ErrLastMember = errors.New("the household's last member cannot delete their account")
	// ErrAlreadyOwner: the household is handed over to the owner themselves.
	ErrAlreadyOwner = errors.New("the member is the household's owner already")
)

// LimitOwnerChange names the limit on handovers that went through: each sends
// two emails.
const (
	LimitOwnerChange = "owner_change"
	ownerChangeMax   = 10
	ownerChangeEvery = time.Hour
)

// keyNewOwner is the log key of the member who became the owner.
const keyNewOwner = "new_owner_id"

// DeleteAccount removes the signed-in member, given their password
// (ErrWrongPassword; *TooManyError while the device waits), as the owner would
// remove them (MembershipService.remove). ErrOwnerMustHandOver or ErrLastMember
// for the owner, before the password is looked at: a member knows both from
// their own screens. The member is told by an email with no link, to the
// address they had.
func (s *OwnAccountService) DeleteAccount(ctx context.Context, password string) error {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return errNotSignedIn
	}
	a := s.accounts
	if err := a.Tx.Do(ctx, func(ctx context.Context) error { return s.mayLeave(ctx, id.MemberID) }); err != nil {
		return err
	}
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return err
	}
	// Reserved before anything changes, as for a new password.
	slot, err := s.mail.reserve()
	if err != nil {
		return ErrAccountMailUnavailable
	}
	defer slot.release()
	var email, lang string
	// The session making the request ends here: held is the check that it was
	// still on.
	err = s.membership.remove(auth.WithoutSessionGuard(ctx), id.MemberID, removal{
		begin: func(context.Context) (uuid.UUID, error) { return id.MemberID, nil },
		held: func(ctx context.Context) error {
			if err := a.Members.HoldToRemove(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
				return s.notToRemove(ctx, id.MemberID)
			} else if err != nil {
				return err
			}
			if err := a.stillSignedIn(ctx, id); err != nil {
				return err
			}
			if err := a.Credentials.HoldVerifier(ctx, id.MemberID, confirmed.credential.PasswordHash); errors.Is(err, store.ErrNotFound) {
				return ErrWrongPassword
			} else if err != nil {
				return err
			}
			var err error
			email, lang, err = s.addressOf(ctx, id.MemberID)
			return err
		},
		refused: func(ctx context.Context) error { return s.notToRemove(ctx, id.MemberID) },
	})
	if err != nil {
		return err
	}
	s.note(ctx, slot, id.MemberID, email, lang, i18n.MailAccountDeletedSubject, i18n.MailAccountDeletedBody)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "account deleted by its member", memberAttr(id.MemberID))
	return nil
}

// mayLeave refuses the owner, inside a transaction: ErrLastMember when nobody
// else is in the household, ErrOwnerMustHandOver otherwise.
func (s *OwnAccountService) mayLeave(ctx context.Context, memberID uuid.UUID) error {
	members, err := s.accounts.Members.List(ctx)
	if err != nil {
		return err
	}
	for _, m := range members {
		switch {
		case m.ID != memberID:
		case !m.Owner:
			return nil
		case len(members) == 1:
			return ErrLastMember
		default:
			return ErrOwnerMustHandOver
		}
	}
	return auth.ErrNotSignedIn
}

// notToRemove says why the member was not there to remove: they became the
// owner, or are removed already.
func (s *OwnAccountService) notToRemove(ctx context.Context, memberID uuid.UUID) error {
	if err := s.mayLeave(ctx, memberID); err != nil {
		return err
	}
	return auth.ErrNotSignedIn
}

// stillSignedIn checks, inside a transaction that ends the session of the
// request itself, that nobody else ended it meanwhile: auth.ErrNotSignedIn.
func (s *AccountService) stillSignedIn(ctx context.Context, id auth.Identity) error {
	session, err := s.Sessions.Get(ctx, id.SessionKey)
	if errors.Is(err, store.ErrNotFound) {
		return auth.ErrNotSignedIn
	}
	if err != nil {
		return err
	}
	if session.MemberID != id.MemberID || sessionOver(session.CreatedAt, session.ExpiresAt, s.now()) {
		return auth.ErrNotSignedIn
	}
	return nil
}

// HandOver makes the member to the household's owner in place of the signed-in
// one, given the password of the latter (ErrWrongPassword; *TooManyError while
// the device waits, or when the household changed its owner too often). Owner
// only (ErrNotOwner). ErrAlreadyOwner for themselves, ErrMemberNotFound for
// nobody of the household. Both are told by an email with no link. It returns
// what the former owner is now.
func (s *OwnAccountService) HandOver(ctx context.Context, to uuid.UUID, password string) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	a := s.accounts
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if _, err := requireOwner(ctx, a.Members); err != nil {
			return err
		}
		if to == id.MemberID {
			return ErrAlreadyOwner
		}
		_, err := a.Members.Get(ctx, to)
		if errors.Is(err, store.ErrNotFound) {
			return ErrMemberNotFound
		}
		return err
	})
	if err != nil {
		return Me{}, err
	}
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return Me{}, err
	}
	slot, err := s.mail.reserve()
	if err != nil {
		return Me{}, ErrAccountMailUnavailable
	}
	defer slot.release()
	giveBack, err := s.changes.count(ctx, a.now(),
		requestLimit{name: LimitOwnerChange, per: perHousehold, max: ownerChangeMax, window: ownerChangeEvery})
	if err != nil {
		return Me{}, err
	}
	changed := false
	defer func() {
		if !changed {
			giveBack()
		}
	}()
	var former, owner Me
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		// The order of a join: the members lock, the household's row, then the
		// members (MemberRepository.HandOver).
		if err := a.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
			return ErrMembersBusy
		} else if err != nil {
			return err
		}
		if err := a.Households.HoldShared(ctx); err != nil {
			return err
		}
		if err := a.Members.HandOver(ctx, id.MemberID, to, a.now()); errors.Is(err, store.ErrNotFound) {
			// One of the two changed meanwhile.
			if _, err := requireOwner(ctx, a.Members); err != nil {
				return err
			}
			return ErrMemberNotFound
		} else if err != nil {
			return err
		}
		if err := a.Credentials.HoldVerifier(ctx, id.MemberID, confirmed.credential.PasswordHash); errors.Is(err, store.ErrNotFound) {
			return ErrWrongPassword
		} else if err != nil {
			return err
		}
		var err error
		if former, err = a.load(ctx, id.MemberID); err != nil {
			return err
		}
		owner, err = a.load(ctx, to)
		return err
	})
	if err != nil {
		return Me{}, err
	}
	changed = true
	s.tellOfHandover(ctx, slot, former, owner)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "household handed over", memberAttr(id.MemberID),
		slog.String(keyNewOwner, to.String()))
	for _, me := range []Me{former, owner} {
		a.publish(ctx, events.ToMember(me.Member.ID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	}
	a.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeMembersChanged})
	a.publish(ctx, events.ToMember(to), events.Message{Type: events.TypeInvitesChanged})
	return former, nil
}

// tellOfHandover hands the queue the emails to the two members, as one job.
func (s *OwnAccountService) tellOfHandover(ctx context.Context, slot *mailSlot, former, owner Me) {
	requestID := observability.RequestIDFrom(ctx)
	slot.send(mailJob{
		run: func(ctx context.Context) {
			ctx = observability.WithRequestID(ctx, requestID)
			s.sendNote(ctx, former.Member.ID, former.Email, former.Member.Language, i18n.MailHandedOverSubject, i18n.MailHandedOverBody)
			s.sendNote(ctx, owner.Member.ID, owner.Email, owner.Member.Language, i18n.MailNewOwnerSubject, i18n.MailNewOwnerBody)
		},
		drop: func(ctx context.Context) {
			s.dropped(requestID, former.Member.ID)(ctx)
			s.dropped(requestID, owner.Member.ID)(ctx)
		},
	})
}
