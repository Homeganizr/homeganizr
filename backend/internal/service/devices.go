package service

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/afterwrite"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/device"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Remembered devices (docs/product.md, "Devices"). A device that has signed in holds a marker; a
// sign-in that presents the marker of one of the typed email's member's
// devices is counted on the device and not on the counters a stranger can
// spend (signInRemembered). Every operation that starts a session also
// makes or renews a device for the member (startSession).
const (
	// DeviceLifetime is how long a device stays remembered without being
	// used. The sweep deletes the devices past it (AccountService.Sweep); until
	// then a device past it is neither matched, listed nor counted.
	DeviceLifetime = 90 * 24 * time.Hour
	// MaxDevices is how many current devices one member has: an eleventh
	// takes the place of the one used longest ago.
	MaxDevices = 10
	// SharedMaxDevices is MaxDevices for the accounts of a public demo, whose
	// visitors would otherwise sign each other out.
	SharedMaxDevices = 500
	// Each sign-in on a new device of a shared account takes a place among
	// its devices, so one client gets so many within sharedSignInWindow:
	// an address SharedSignIns, an IPv6 /48 sharedNetworkSignIns.
	SharedSignIns        = 20
	sharedNetworkSignIns = 40
	sharedSignInWindow   = time.Hour
)

// The limit on a member removing devices, kept in memory like
// the other writes of a member, far above what a hand does.
const (
	DeviceWriteRatePerMinute = 60
	DeviceWriteBurst         = 20
)

// LimitDeviceWrites is the TooManyError.Limit of a member removing devices
// too fast.
const LimitDeviceWrites = "device_writes"

// Why a request about a device is refused.
var (
	// ErrDeviceNotFound: the member has no such device. Another member's
	// device and an unknown id get it too.
	ErrDeviceNotFound = errors.New("the member has no such device")
	// ErrCurrentDevice: the device is the one making the request.
	ErrCurrentDevice = errors.New("the device is the one making the request")
)

// deviceGrant is what starting a session gave the browser.
type deviceGrant struct {
	deviceID uuid.UUID
	// markers is what the browser's devices cookie holds from now on.
	markers []string
	// ended are the sessions of the devices that gave way, or of the device's
	// previous sign-in.
	ended []store.EndedSession
}

// startSession makes or renews the device of a new session and creates the
// session, in the transaction of ctx. The caller holds the
// member's row for the count to be exact (Members.HoldExclusive), or the
// member is new in this transaction.
//
// Lock order, the one every place that ends devices and sessions together
// follows (the sweep, a reset, a member's removal, removing a device, this):
// the member's row, then the member's devices (by id when several), then their
// sessions. A sign-in, removing a device and signing out everywhere else all
// hold the member's row FOR NO KEY UPDATE, so they take turns there. The devices that give
// way are locked before their sessions are ended, and so is the device that is
// renewed.
//
// With known (a device of this member that the sign-in matched), the device
// is renewed: a new marker in its row, its label as of this request, its
// count of wrong tries cleared only when the caller says so (clearTries, see
// startSessionBorn), and its previous session replaced. Without
// it, a device is made. Either way the member ends with at most MaxDevices
// current devices, this one among them: the other used longest ago goes, with
// its sessions, never the device signing in.
//
// A member who has two-step sign-in on gets no session here, whatever the way
// they came: errSecondStepSkipped. Only CompleteSignIn starts one for them.
func (s *AccountService) startSession(ctx context.Context, memberID uuid.UUID, sessionHash []byte, now time.Time, known *store.Device) (deviceGrant, error) {
	if on, err := s.hasTwoStep(ctx, memberID); err != nil {
		return deviceGrant{}, err
	} else if on {
		return deviceGrant{}, errSecondStepSkipped
	}
	return s.startSessionBorn(ctx, memberID, sessionHash, now, now, known, true)
}

// startSessionBorn is startSession for a session that carries the start of
// another, born: its absolute end (SessionMaxLife) is counted from there, so
// that replacing a session without a password never lengthens a sign-in.
// Every other start is born now.
//
// The count of wrong tries of a device that is renewed (known) is cleared
// only when clearTries is true: only a start that follows a right password
// says so (startSession). A session replaced without a password
// (SignOutOthers) keeps the count and its pause as they are, so a copied
// session cannot restart the ladder by replacing itself.
func (s *AccountService) startSessionBorn(ctx context.Context, memberID uuid.UUID, sessionHash []byte, now, born time.Time, known *store.Device, clearTries bool) (deviceGrant, error) {
	req := device.From(ctx)
	marker, markerHash, err := device.NewMarker()
	if err != nil {
		return deviceGrant{}, err
	}
	browser, system := device.Classify(req.UserAgent)
	var grant deviceGrant
	// Lock first, then count: a removal of one of the member's devices that is
	// under way holds that device's row, and the count must not include a
	// device that is about to be gone, or one more would be displaced than
	// the limit asks (a browser signed out unasked). The ids come from a read
	// without locks; the count is taken again once they are held, and a
	// device removed meanwhile is no longer in it.
	after := now.Add(-DeviceLifetime)
	seen, err := s.Devices.Current(ctx, memberID, after)
	if err != nil {
		return deviceGrant{}, err
	}
	if len(seen) > 0 {
		ids := make([]uuid.UUID, 0, len(seen))
		for _, c := range seen {
			ids = append(ids, c.ID)
		}
		if err := s.Devices.Lock(ctx, ids); err != nil {
			return deviceGrant{}, err
		}
	}
	current, err := s.Devices.Current(ctx, memberID, after)
	if err != nil {
		return deviceGrant{}, err
	}
	others := make([]uuid.UUID, 0, len(current))
	for _, c := range current {
		if known == nil || c.ID != known.ID {
			others = append(others, c.ID)
		}
	}
	if over := len(others) - (s.maxDevices() - 1); over > 0 {
		gone := others[:over]
		if grant.ended, err = s.Devices.EndSessions(ctx, gone); err != nil {
			return deviceGrant{}, err
		}
		if err := s.Devices.Delete(ctx, gone); err != nil {
			return deviceGrant{}, err
		}
	}
	replaced := "" // the presented marker that known had
	if known != nil {
		if err := s.Devices.Rotate(ctx, known.ID, markerHash, browser, system, now, clearTries); err != nil {
			return deviceGrant{}, err
		}
		previous, err := s.Devices.EndSessions(ctx, []uuid.UUID{known.ID})
		if err != nil {
			return deviceGrant{}, err
		}
		grant.ended = append(grant.ended, previous...)
		grant.deviceID = known.ID
		for _, m := range req.Markers {
			if h, ok := device.Hash(m); ok && string(h) == string(known.MarkerHash) {
				replaced = m
			}
		}
	} else {
		if grant.deviceID, err = uuid.NewV7(); err != nil {
			return deviceGrant{}, err
		}
		if err := s.Devices.Create(ctx, store.NewDevice{
			ID: grant.deviceID, MemberID: memberID, MarkerHash: markerHash, Browser: browser, System: system, At: now,
		}); err != nil {
			return deviceGrant{}, err
		}
	}
	if err := s.Sessions.Create(ctx, store.Session{
		TokenHash: sessionHash, MemberID: memberID, DeviceID: grant.deviceID, CreatedAt: born, LastUsedAt: now, ExpiresAt: sessionEnd(born, now),
	}); err != nil {
		return deviceGrant{}, err
	}
	live, err := s.liveMarkers(ctx, req.Markers, replaced, now)
	if err != nil {
		return deviceGrant{}, err
	}
	grant.markers = device.Next(req.Markers, replaced, marker, live)
	return grant, nil
}

// countSharedSignIn counts a sign-in with the right password to a shared
// account, so that no one client fills the account's devices and signs the
// other visitors out. It returns a *TooManyError at the limit.
func (s *AccountService) countSharedSignIn(ctx context.Context, client Client, now time.Time) error {
	if !s.cfg.SharedAccounts {
		return nil
	}
	_, err := s.sharedSignIns.count(ctx, now, clientLimits(LimitSignIn, client, SharedSignIns, sharedNetworkSignIns, sharedSignInWindow)...)
	return err
}

func (s *AccountService) maxDevices() int {
	if s.cfg.SharedAccounts {
		return SharedMaxDevices
	}
	return MaxDevices
}

// liveMarkers tells which of the presented markers (all but replaced) belong to
// a current device, so that a marker that belongs to nothing is the one to give
// way when the cookie is full (device.Next). It looks only when the cookie
// would be over its limit: the answer for a request that carries few markers is
// what it was without the look. nil means not looked at.
func (s *AccountService) liveMarkers(ctx context.Context, presented []string, replaced string, now time.Time) (map[string]bool, error) {
	var hashes [][]byte
	byHash := map[string]string{}
	for _, m := range presented {
		if h, ok := device.Hash(m); ok && m != replaced {
			hashes = append(hashes, h)
			byHash[string(h)] = m
		}
	}
	if len(hashes)+1 <= device.MaxMarkers {
		return nil, nil
	}
	found, err := s.Devices.LiveMarkers(ctx, hashes, now.Add(-DeviceLifetime))
	if err != nil {
		return nil, err
	}
	live := make(map[string]bool, len(found))
	for _, h := range found {
		live[byHash[string(h)]] = true
	}
	return live, nil
}

// sessionStarted tells what a committed session start changed: the windows of
// the sessions that gave way go to sign-in, and the member's screens read
// their devices again, and the answer sets the devices cookie.
func (s *AccountService) sessionStarted(ctx context.Context, memberID uuid.UUID, grant deviceGrant) {
	device.Set(ctx, grant.markers)
	for _, e := range grant.ended {
		s.publish(ctx, events.ToSession(e.MemberID, e.TokenHash), events.Message{Type: events.TypeSessionEnded})
	}
	s.publish(ctx, events.ToMember(memberID), events.Message{Type: events.TypeDevicesChanged})
}

// deviceRule is the ladder of a device's wrong tries: that of the email and
// address pair (5 wrong tries, then pauses of 1, 2, 4, 8 and 15 minutes).
var deviceRule = triesRule{threshold: PairThreshold}

// countDeviceTry counts one try on d, whose row the caller holds and then
// saves the result to. While the device is paused it counts nothing and
// returns a *TooManyError.
func (s *AccountService) countDeviceTry(ctx context.Context, d store.Device, now time.Time) (store.Tries, error) {
	if wait := pausedFor(d.Tries, now); wait > 0 {
		return store.Tries{}, &TooManyError{Limit: LimitSignIn, RetryAfter: wait}
	}
	t := countTry(d.Tries, now, deviceRule)
	if pause := pausedFor(t, now); pause > 0 {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "sign-in tries paused",
			slog.String(keyLimit, triesDevice), slog.String(observability.KeyDeviceID, d.ID.String()), observability.Millis(keyPauseMS, pause))
	}
	return t, nil
}

// checkDevicePassword tells whether password is that of cred, for a try
// counted on a device. Hashing is admitted one try at a time per device,
// outside the caps on addresses and on the waiting room (Passwords.
// AdmitRemembered). An error means that nothing was compared.
func (s *AccountService) checkDevicePassword(ctx context.Context, deviceID uuid.UUID, password string, cred store.Credential) (bool, error) {
	release, err := s.Passwords.AdmitRemembered(deviceID.String())
	if err != nil {
		if n := s.hashingWarn.note(hashingDevice, s.now()); n > 0 {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "password hashing refused: a remembered device already has a try",
				slog.String(keyLimit, hashingDevice), slog.Int(keyRefused, n))
		}
		return false, &TooManyError{Limit: LimitSignIn, RetryAfter: hashingRetryAfter}
	}
	defer release()
	return s.Passwords.Verify(ctx, password, cred.PasswordHash)
}

// signInRemembered is the sign-in of a browser that presents device markers,
// when one of them is a current device of the member who has the typed email
// handled is false when none is: the request is then an ordinary one, and
// nothing has been counted. The lookup joins on the typed email, so it finds a
// row or nothing, whether the email has an account or not: a marker is no way
// to ask.
//
// It touches none of the counts a stranger can spend (tryCounter). The
// device's own count is kept on its row: a try is counted before the password
// is hashed, under the row's lock, so tries sent together cannot exceed the
// ladder, and a try during a pause is refused without being checked. On
// success the device's count is cleared in the transaction that renews it.
func (s *AccountService) signInRemembered(ctx context.Context, email, password string, now time.Time, open opener) (out SignedIn, handled bool, err error) {
	hashes := device.Hashes(device.From(ctx).Markers)
	if len(hashes) == 0 {
		return SignedIn{}, false, nil
	}
	var (
		dev     store.Device
		cred    store.Credential
		counted store.Tries
	)
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if dev, err = s.Devices.FindForSignIn(ctx, email, hashes, now.Add(-DeviceLifetime)); err != nil {
			return err
		}
		if cred, err = s.Credentials.FindByEmail(ctx, email); err != nil {
			return err
		}
		if counted, err = s.countDeviceTry(ctx, dev, now); err != nil {
			return err
		}
		return s.Devices.SaveTries(ctx, dev.ID, counted)
	})
	if errors.Is(err, store.ErrNotFound) {
		return SignedIn{}, false, nil
	}
	if err != nil {
		return SignedIn{}, true, err
	}

	right, err := s.checkDevicePassword(ctx, dev.ID, password, cred)
	if err != nil {
		s.settleDevice(ctx, dev, counted, false)
		return SignedIn{}, true, err
	}
	if !right {
		return SignedIn{}, true, ErrInvalidCredentials
	}
	out, err = s.openSession(ctx, cred, &dev, now, open)
	switch {
	case errors.Is(err, ErrInvalidCredentials):
	case out.SecondStep != nil, err != nil && s.needsCode(ctx, cred.MemberID):
		// As for an ordinary sign-in: given back, and no more.
		s.settleDevice(ctx, dev, counted, false)
	case err != nil, open != nil:
		// A failure says nothing against the password; and with open no session
		// renewed the device, which clears its count otherwise.
		s.settleDevice(ctx, dev, counted, true)
	}
	return out, true, err
}

// hashingDevice names the bound of the hashing queue a remembered device
// meets (log only).
const hashingDevice = "hashing_per_device"

// settleTimeout bounds giving back a try counted on a device, which runs even
// when the client has gone away.
const settleTimeout = 5 * time.Second

// settledTries is the count of a device, current, once the try that made it
// counted is settled: it starts again when the password was right, and the
// try alone is taken back when it never reached the password check. before is
// the count before the try.
func settledTries(current, before, counted store.Tries, right bool) store.Tries {
	if right {
		return store.Tries{}
	}
	return giveBackTry(current, before, counted)
}

// settleDevice settles a try counted on dev (settledTries). A device that is
// gone has nothing to give back. A failure is logged at Warn, and the try then
// stays counted. It is not held to the session that made the try.
func (s *AccountService) settleDevice(ctx context.Context, dev store.Device, counted store.Tries, right bool) {
	settling, cancel := context.WithTimeout(context.WithoutCancel(ctx), settleTimeout)
	defer cancel()
	err := s.Tx.Do(auth.WithoutSessionGuard(settling), func(ctx context.Context) error {
		d, err := s.Devices.GetForUpdate(ctx, dev.MemberID, dev.ID)
		if err != nil {
			return err
		}
		return s.Devices.SaveTries(ctx, dev.ID, settledTries(d.Tries, dev.Tries, counted, right))
	})
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "password try not given back",
			slog.String(observability.KeyMemberID, dev.MemberID.String()),
			slog.String(observability.KeyDeviceID, dev.ID.String()), observability.Err(err))
	}
}

// DeviceService lists a member's devices and lets them remove one.
type DeviceService struct {
	accounts *AccountService
	limiter  *MemberLimiter
}

// NewDeviceService returns the service. limiter limits a member's removals;
// nil for none.
func NewDeviceService(accounts *AccountService, limiter *MemberLimiter) *DeviceService {
	return &DeviceService{accounts: accounts, limiter: limiter}
}

// DeviceView is a device as its member sees it. Nothing about tries or
// pauses.
type DeviceView struct {
	ID              uuid.UUID
	Browser, System string
	Current         bool
	SignedIn        bool
	LastUsedAt      time.Time
}

// List returns the signed-in member's own devices: this one first, then the
// others, the most recently used first. Nobody sees another member's devices.
func (s *DeviceService) List(ctx context.Context) ([]DeviceView, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return nil, errNotSignedIn
	}
	a := s.accounts
	now := a.now()
	var (
		rows    []store.DeviceListing
		session store.Session
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if session, err = a.Sessions.Get(ctx, id.SessionKey); err != nil {
			return err
		}
		rows, err = a.Devices.ListForMember(ctx, id.MemberID, now, now.Add(-DeviceLifetime), now.Add(-SessionMaxLife))
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		// Ended while this request was on its way.
		return nil, auth.ErrNotSignedIn
	}
	if err != nil {
		return nil, err
	}
	out := make([]DeviceView, 0, len(rows))
	for _, r := range rows {
		v := DeviceView{ID: r.ID, Browser: r.Browser, System: r.System, SignedIn: r.SignedIn, LastUsedAt: r.LastUsedAt, Current: r.ID == session.DeviceID}
		if v.Current {
			out = append([]DeviceView{v}, out...)
		} else if !a.cfg.SharedAccounts { // the others are strangers'

			out = append(out, v)
		}
	}
	return out, nil
}

// Remove forgets one of the signed-in member's devices other than the one
// making the request: the row stays, marked, with the hash of its marker
// erased, and its session ends (ErrCurrentDevice for this device,
// ErrDeviceNotFound for another member's or an unknown id). The windows open on
// that session go to sign-in, and every screen of the member reads their
// devices again.
func (s *DeviceService) Remove(ctx context.Context, deviceID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if s.limiter != nil {
		if ok, retry := s.limiter.Allow(ctx, id.MemberID); !ok {
			return &TooManyError{Limit: LimitDeviceWrites, RetryAfter: retry}
		}
	}
	a := s.accounts
	now := a.now()
	var ended []store.EndedSession
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		// The member's row first, and exclusively, as a sign-in and signing
		// out everywhere else take it: what ends this
		// member's sessions then happens one after the other, so the final
		// session check of two such requests never waits crosswise.
		if err := a.Members.HoldExclusive(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		session, err := a.Sessions.Get(ctx, id.SessionKey)
		if errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		if session.DeviceID == deviceID {
			return ErrCurrentDevice
		}
		if err := a.Devices.Remove(ctx, id.MemberID, deviceID, now, now.Add(-DeviceLifetime)); errors.Is(err, store.ErrNotFound) {
			return ErrDeviceNotFound
		} else if err != nil {
			return err
		}
		ended, err = a.Devices.EndSessions(ctx, []uuid.UUID{deviceID})
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "device removed",
		slog.String(observability.KeyMemberID, id.MemberID.String()), slog.String(observability.KeyDeviceID, deviceID.String()))
	for _, e := range ended {
		a.publish(ctx, events.ToSession(e.MemberID, e.TokenHash), events.Message{Type: events.TypeSessionEnded})
	}
	a.publish(ctx, events.ToMember(id.MemberID), events.Message{Type: events.TypeDevicesChanged})
	return nil
}

// SignedOutOthers is what signing out everywhere else gave the asking
// browser: the value of its new session, and how long the session lasts, for
// the age of the cookie that carries it.
type SignedOutOthers struct {
	Token     string
	Remaining time.Duration
}

// SignOutOthers signs the member out everywhere but on the device making the
// request, and forgets those devices, in one transaction in the lock order of
// startSession: the member's row, then their devices, then their sessions.
//
//   - Every session of the member ends.
//   - Every device of the member but this one is marked removed, its marker's
//     hash erased, in one statement.
//   - This device gets a new session and a new marker, as a sign-in from a
//     remembered device does, but the new session takes the start of the one
//     it replaces: the absolute end of a sign-in does not move, so a stolen
//     session cannot buy time by asking.
//
// The member's row is held exclusively, as a sign-in does, so that a sign-in
// of the same member on another browser either commits first and is ended
// here, or waits and starts after; none that began before this commit
// survives it. ErrNotSignedIn (auth) when the session was ended meanwhile.
// Once committed, every window on an ended session, the asking one's old one
// included, is sent session.ended after the answer has been written
// (afterwrite), and the member's screens read their devices again.
func (s *DeviceService) SignOutOthers(ctx context.Context) (SignedOutOthers, error) {
	id, ok := auth.From(ctx)
	if !ok || id.SessionKey == nil {
		return SignedOutOthers{}, errNotSignedIn
	}
	if s.limiter != nil {
		if ok, retry := s.limiter.Allow(ctx, id.MemberID); !ok {
			return SignedOutOthers{}, &TooManyError{Limit: LimitDeviceWrites, RetryAfter: retry}
		}
	}
	a := s.accounts
	now := a.now()
	token, tokenHash, err := newSessionToken()
	if err != nil {
		return SignedOutOthers{}, err
	}
	var out keptDevice
	// The session making the request is ended and replaced here, and found
	// ended by someone else below: this work is its own check, so it is not
	// held to the session being on at its end (it no longer is).
	err = a.Tx.Do(auth.WithoutSessionGuard(ctx), func(ctx context.Context) error {
		var err error
		out, err = a.keepOnlyThisDevice(ctx, id, tokenHash, now, false)
		return err
	})
	if err != nil {
		return SignedOutOthers{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "member signed out everywhere else",
		slog.String(observability.KeyMemberID, id.MemberID.String()), slog.String(observability.KeyDeviceID, out.grant.deviceID.String()),
		slog.Int(observability.KeyCount, len(out.ended)))
	a.onlyThisDeviceKept(ctx, id.MemberID, out)
	return SignedOutOthers{Token: token, Remaining: out.remaining}, nil
}

// keptDevice is what keepOnlyThisDevice did.
type keptDevice struct {
	grant     deviceGrant
	ended     []store.EndedSession
	remaining time.Duration // how long the new session lasts
}

// keepOnlyThisDevice ends every session of the member and forgets every
// device but the one of the session making the request, which gets a new
// session (tokenHash) and a new marker, inside a transaction that is not held
// to that session (auth.WithoutSessionGuard): it is its own check. passwordGiven
// says that the member's password was right for this request: the new session
// then starts now and the device's count of wrong tries starts again, as at a
// sign-in. Otherwise, and always for a member who has two-step sign-in on (a
// sign-in takes their code too), it takes the start of the one it replaces, and
// the count stays. auth.ErrNotSignedIn when the session was ended meanwhile.
func (s *AccountService) keepOnlyThisDevice(ctx context.Context, id auth.Identity, tokenHash []byte, now time.Time, passwordGiven bool) (keptDevice, error) {
	if err := s.Members.HoldExclusive(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
		return keptDevice{}, auth.ErrNotSignedIn
	} else if err != nil {
		return keptDevice{}, err
	}
	asking, err := s.Sessions.Get(ctx, id.SessionKey)
	if errors.Is(err, store.ErrNotFound) {
		return keptDevice{}, auth.ErrNotSignedIn
	} else if err != nil {
		return keptDevice{}, err
	}
	if asking.MemberID != id.MemberID || sessionOver(asking.CreatedAt, asking.ExpiresAt, now) {
		return keptDevice{}, auth.ErrNotSignedIn
	}
	known, err := s.Devices.Get(ctx, asking.DeviceID)
	if errors.Is(err, store.ErrNotFound) {
		return keptDevice{}, auth.ErrNotSignedIn
	} else if err != nil {
		return keptDevice{}, err
	}
	// Takes every device of the member, the asking one included, FOR UPDATE
	// before any session is deleted below: the password check holds that
	// device and then waits on this session, so the device must be taken
	// first. The rotation in startSessionBorn finds its row already held.
	if err := s.Devices.RemoveAllBut(ctx, id.MemberID, known.ID, now); err != nil {
		return keptDevice{}, err
	}
	var out keptDevice
	if out.ended, err = s.Sessions.DeleteAllOf(ctx, id.MemberID); err != nil {
		return keptDevice{}, err
	}
	// The session making the request was ended by someone else since it
	// was identified (signed out, its device removed): nothing is left to
	// sign in again, and nothing is changed.
	if !slices.ContainsFunc(out.ended, func(e store.EndedSession) bool { return bytes.Equal(e.TokenHash, id.SessionKey) }) {
		return keptDevice{}, auth.ErrNotSignedIn
	}
	twoStep, err := s.hasTwoStep(ctx, id.MemberID)
	if err != nil {
		return keptDevice{}, err
	}
	asSignIn, born := passwordGiven && !twoStep, asking.CreatedAt
	if asSignIn {
		born = now
	}
	if out.grant, err = s.startSessionBorn(ctx, id.MemberID, tokenHash, now, born, &known, asSignIn); errors.Is(err, store.ErrNotFound) {
		return keptDevice{}, auth.ErrNotSignedIn
	} else if err != nil {
		return keptDevice{}, err
	}
	out.remaining = sessionEnd(born, now).Sub(now)
	return out, nil
}

// onlyThisDeviceKept tells what a committed keepOnlyThisDevice changed: the
// devices cookie of the answer, then, once the answer is written, the windows
// of every ended session, this browser's included, and the member's screens.
func (s *AccountService) onlyThisDeviceKept(ctx context.Context, memberID uuid.UUID, out keptDevice) {
	device.Set(ctx, out.grant.markers)
	afterwrite.Do(ctx, func() {
		for _, e := range out.ended {
			s.publish(ctx, events.ToSession(e.MemberID, e.TokenHash), events.Message{Type: events.TypeSessionEnded})
		}
		s.publish(ctx, events.ToMember(memberID), events.Message{Type: events.TypeDevicesChanged})
	})
}
