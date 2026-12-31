package service

import (
	"context"
	"errors"
	"log/slog"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a change a member makes to their own account is refused.
var (
	// ErrColourTaken: another member has the colour.
	ErrColourTaken = errors.New("another member has this colour")
	// ErrInvalidColour is a colour that is not one of MemberColours.
	ErrInvalidColour = errors.New("the colour is not one the app knows")
	// ErrNoProfileChange is a change of the profile that names nothing (the
	// contract requires one).
	ErrNoProfileChange = errors.New("nothing to change in the profile")
	// ErrAccountMailUnavailable: the emails a change sends cannot be taken
	// for delivery now. Nothing was changed.
	ErrAccountMailUnavailable = errors.New("account emails cannot be accepted for delivery right now")
)

const (
	// LimitProfileWrites names the limit on a member changing their name and
	// colour, kept in memory like the member's other writes.
	LimitProfileWrites        = "profile_writes"
	ProfileWriteRatePerMinute = 20
	ProfileWriteBurst         = 10

	// LimitPasswordChange names the limit on changes of password that went
	// through: each sends an email. Wrong passwords are counted on the device
	// (ConfirmPassword), not here.
	LimitPasswordChange = "password_change"
	passwordChangeMax   = 10
	passwordChangeEvery = time.Hour
)

// OwnAccountService changes what is a member's alone: their name and colour,
// their password, their email and whether they have an account at all
// (docs/product.md, "Me"), and for the household's owner, that they are it.
// Nobody changes another member's, the owner included: every method acts on the
// signed-in member. Its emails go through the queue of the
// password reset emails.
type OwnAccountService struct {
	accounts *AccountService
	mail     *MailQueue
	origin   string
	invites  store.InviteRepository
	// membership removes the member who deletes their account.
	membership *MembershipService
	// lifetime is how long the link of a change of email works.
	lifetime time.Duration
	limiter  *MemberLimiter
	// changes counts what a member asked for, and links the tries at using a
	// link. They are apart, so that no flood of strangers makes room at the
	// expense of the members' own counts.
	changes, links *requestLimiter
}

// NewOwnAccountService returns the service. origin is the public web address
// the links of its emails open, lifetime how long such a link works, and
// limiter limits a member's changes of name and colour (nil for none).
func NewOwnAccountService(accounts *AccountService, mail *MailQueue, origin string, invites store.InviteRepository, membership *MembershipService, lifetime time.Duration, limiter *MemberLimiter) *OwnAccountService {
	return &OwnAccountService{accounts: accounts, mail: mail, origin: origin, invites: invites, membership: membership, lifetime: lifetime, limiter: limiter,
		changes: newRequestLimiter(accounts.Limits, "account_changes"), links: newRequestLimiter(accounts.Limits, "email_changes")}
}

// UpdateProfile saves the signed-in member's name and colour; nil keeps one
// as it is. The name follows the rule of the setup (cleanPersonName). A colour
// another member has is ErrColourTaken. The member's screens are sent
// me.updated, and the household's members.changed.
func (s *OwnAccountService) UpdateProfile(ctx context.Context, name, colour *string) (Me, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Me{}, errNotSignedIn
	}
	var change store.MemberProfile
	if name == nil && colour == nil {
		return Me{}, ErrNoProfileChange
	}
	if name != nil {
		clean, err := cleanPersonName(*name)
		if err != nil {
			return Me{}, err
		}
		change.Name = clean
	}
	if colour != nil {
		if !slices.Contains(MemberColours, *colour) {
			return Me{}, ErrInvalidColour
		}
		change.Colour = *colour
	}
	if s.limiter != nil {
		if ok, retry := s.limiter.Allow(ctx, id.MemberID); !ok {
			return Me{}, &TooManyError{Limit: LimitProfileWrites, RetryAfter: retry}
		}
	}
	a := s.accounts
	now := a.now()
	var me Me
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if change.Colour != "" {
			// A person who joins takes the first free colour under this lock.
			if err := a.Members.Lock(ctx); errors.Is(err, store.ErrMembersBusy) {
				return ErrMembersBusy
			} else if err != nil {
				return err
			}
		}
		if err := a.Members.UpdateProfile(ctx, id.MemberID, change, now); errors.Is(err, store.ErrColourTaken) {
			return ErrColourTaken
		} else if err != nil {
			return err
		}
		var err error
		me, err = a.load(ctx, id.MemberID)
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		// Removed while this request was on its way.
		return Me{}, auth.ErrNotSignedIn
	}
	if err != nil {
		return Me{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member profile changed", memberAttr(id.MemberID))
	a.publish(ctx, events.ToMember(id.MemberID), events.Message{Type: events.TypeMeUpdated, Payload: me})
	a.publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeMembersChanged})
	return me, nil
}

func memberAttr(id uuid.UUID) slog.Attr {
	return slog.String(observability.KeyMemberID, id.String())
}

// ChangePassword sets the signed-in member's password to newPassword, given
// their current one (ErrWrongPassword; *TooManyError while the device waits:
// the count is ConfirmPassword's). It does what a reset link does
// (PasswordResetService.Reset): every other session of the member ends, every
// other device is forgotten, and their reset links and waiting change of email
// stop working. The device making the request stays, with a new session and a
// new marker, both returned as SignOutOthers returns them: a copy of the
// session it had stops working. The member is told by an email with no link.
func (s *OwnAccountService) ChangePassword(ctx context.Context, password, newPassword string) (SignedOutOthers, error) {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return SignedOutOthers{}, errNotSignedIn
	}
	if err := checkNewPassword(newPassword); err != nil {
		return SignedOutOthers{}, err
	}
	a := s.accounts
	confirmed, err := a.confirmPassword(ctx, password)
	if err != nil {
		return SignedOutOthers{}, err
	}
	// Reserved before anything changes: a password is never changed without
	// the email that says so.
	slot, err := s.mail.reserve()
	if err != nil {
		return SignedOutOthers{}, ErrAccountMailUnavailable
	}
	defer slot.release()
	giveBack, err := s.changes.count(ctx, a.now(),
		requestLimit{name: LimitPasswordChange, per: perMember, value: id.MemberID.String(), max: passwordChangeMax, window: passwordChangeEvery})
	if err != nil {
		return SignedOutOthers{}, err
	}
	changed := false
	defer func() {
		if !changed {
			giveBack()
		}
	}()
	newHash, err := s.hashNew(ctx, confirmed.deviceID, newPassword)
	if err != nil {
		return SignedOutOthers{}, err
	}
	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedOutOthers{}, err
	}
	now := a.now()
	var (
		out         keptDevice
		email, lang string
	)
	// The session making the request is replaced here: keepOnlyThisDevice is
	// the check that it was still on.
	err = a.Tx.Do(auth.WithoutSessionGuard(ctx), func(ctx context.Context) error {
		if err := a.holdConfirmed(ctx, confirmed.credential); err != nil {
			return err
		}
		if err := a.Credentials.SetPassword(ctx, id.MemberID, newHash, now); err != nil {
			return err
		}
		if err := a.PasswordResets.DeleteAllOf(ctx, id.MemberID); err != nil {
			return err
		}
		// Without a message of its own: every connection of the member ends.
		if _, err := a.EmailChanges.Delete(ctx, id.MemberID); err != nil {
			return err
		}
		// A sign-in that waits for a code, which someone with the old password
		// began.
		if err := a.TwoStep.DropWaiting(ctx, id.MemberID); err != nil {
			return err
		}
		// And an assistant that waits for their approval, for the same reason.
		if err := a.Connections.DropApprovals(ctx, id.MemberID); err != nil {
			return err
		}
		var err error
		if out, err = a.keepOnlyThisDevice(ctx, id, tokenHash, now, true); err != nil {
			return err
		}
		email, lang, err = s.addressOf(ctx, id.MemberID)
		return err
	})
	if err != nil {
		return SignedOutOthers{}, err
	}
	changed = true
	s.note(ctx, slot, id.MemberID, email, lang, i18n.MailPasswordChangedSubject, i18n.MailPasswordChangedBody)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "password changed", memberAttr(id.MemberID),
		slog.String(observability.KeyDeviceID, out.grant.deviceID.String()), slog.Int(observability.KeyCount, len(out.ended)))
	a.onlyThisDeviceKept(ctx, id.MemberID, out)
	return SignedOutOthers{Token: token, Remaining: out.remaining}, nil
}

// hashNew hashes a new password for a member whose current one was right on
// the device: outside the caps on addresses, as the check of the current one.
func (s *OwnAccountService) hashNew(ctx context.Context, deviceID uuid.UUID, password string) (string, error) {
	release, err := s.accounts.Passwords.AdmitRemembered(deviceID.String())
	if err != nil {
		return "", &TooManyError{Limit: LimitSignIn, RetryAfter: hashingRetryAfter}
	}
	defer release()
	return s.accounts.Passwords.Hash(ctx, password)
}

// holdConfirmed holds the member's row, then their credential, inside a
// transaction, as every change of how a member signs in does, and requires the
// password that was checked to still be the member's: ErrWrongPassword when it
// was changed since.
func (s *AccountService) holdConfirmed(ctx context.Context, confirmed store.Credential) error {
	if err := s.Members.HoldExclusive(ctx, confirmed.MemberID); errors.Is(err, store.ErrNotFound) {
		return auth.ErrNotSignedIn
	} else if err != nil {
		return err
	}
	err := s.Credentials.HoldVerifier(ctx, confirmed.MemberID, confirmed.PasswordHash)
	if errors.Is(err, store.ErrNotFound) {
		return ErrWrongPassword
	}
	return err
}

// addressOf is the member's email and language, inside a transaction.
func (s *OwnAccountService) addressOf(ctx context.Context, memberID uuid.UUID) (email, language string, err error) {
	me, err := s.accounts.load(ctx, memberID)
	return me.Email, me.Member.Language, err
}

// note hands the queue a short email with no link that tells a member what
// happened to their account.
func (s *OwnAccountService) note(ctx context.Context, slot *mailSlot, memberID uuid.UUID, to, language string, subject, body i18n.MessageID) {
	requestID := observability.RequestIDFrom(ctx)
	slot.send(mailJob{
		run: func(ctx context.Context) {
			ctx = observability.WithRequestID(ctx, requestID)
			s.sendNote(ctx, memberID, to, language, subject, body)
		},
		drop: s.dropped(requestID, memberID),
	})
}

// sendNote sends such an email now, in a mail worker.
func (s *OwnAccountService) sendNote(ctx context.Context, memberID uuid.UUID, to, language string, subject, body i18n.MessageID) {
	s.logSent(ctx, memberID, s.mail.deliver(ctx, noteMessage(to, language, subject, body)))
}

func noteMessage(to, language string, subject, body i18n.MessageID) mail.Message {
	lang := i18n.Match(language)
	return mail.Message{To: to, Subject: i18n.Render(lang, subject, nil), Text: i18n.Render(lang, body, nil)}
}

func (s *OwnAccountService) logSent(ctx context.Context, memberID uuid.UUID, err error) {
	log := observability.FromContext(ctx)
	switch {
	case errors.Is(err, context.Canceled):
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "account email delivery failed", memberAttr(memberID), observability.Err(err))
	default:
		log.LogAttrs(ctx, slog.LevelInfo, "account emails handled", memberAttr(memberID))
	}
}

// dropped logs an email the stopping queue will not send.
func (s *OwnAccountService) dropped(requestID string, memberID uuid.UUID) func(context.Context) {
	return func(ctx context.Context) {
		ctx = observability.WithRequestID(ctx, requestID)
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "account email not sent: the mail queue is stopping", memberAttr(memberID))
	}
}
