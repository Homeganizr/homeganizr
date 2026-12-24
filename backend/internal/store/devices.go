package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Device is a browser that has signed in for a member and is remembered. What
// makes it remembered, the marker the browser keeps, is stored only as a hash
// and is never read back.
type Device struct {
	ID       uuid.UUID
	MemberID uuid.UUID
	// MarkerHash is the hash of the marker the device holds, as a sign-in
	// reads it to tell which of the presented markers it matched.
	MarkerHash []byte
	// Browser and System are closed lists of families ("firefox", "mac", ...,
	// "other"), worked out at each sign-in.
	Browser, System string
	LastUsedAt      time.Time
	// Tries is the device's own count of wrong tries.
	Tries Tries
}

// Tries is a count of wrong tries at a password, and the pauses it started
// (service/tries.go has the rules).
type Tries struct {
	Failures int
	// Level is how many pauses there were so far: each one is longer.
	Level         int
	BlockedUntil  *time.Time
	LastFailureAt *time.Time
	// CountingSince is when the current count of Failures started.
	CountingSince *time.Time
}

// NewDevice is a device to create for a member.
type NewDevice struct {
	ID              uuid.UUID
	MemberID        uuid.UUID
	MarkerHash      []byte
	Browser, System string
	At              time.Time
}

// DeviceRef is a device of a member, for the count that caps them.
type DeviceRef struct {
	ID         uuid.UUID
	LastUsedAt time.Time
}

// DeviceListing is a device as its member lists it.
type DeviceListing struct {
	ID              uuid.UUID
	Browser, System string
	LastUsedAt      time.Time
	// SignedIn: the device has a session that is still on.
	SignedIn bool
}

// EndedSession is a session that ended with its device.
type EndedSession struct {
	TokenHash []byte
	MemberID  uuid.UUID
}

// DeviceRepository stores remembered devices. A removed device is never
// returned nor changed. Whatever ends devices and their sessions in one
// transaction takes the member's row first (MemberRepository.HoldExclusive),
// then the devices by id, then the sessions.
type DeviceRepository interface {
	// FindForSignIn returns the device that holds one of the markers and
	// belongs to the member with the normalised email, locked until the
	// transaction ends; ErrNotFound when there is none: no marker, an unknown
	// or forgotten one, one of another member, an email with no account, a
	// device last used before after.
	FindForSignIn(ctx context.Context, email string, markerHashes [][]byte, after time.Time) (Device, error)
	// Get returns a device, or ErrNotFound.
	Get(ctx context.Context, id uuid.UUID) (Device, error)
	// GetForUpdate returns a device of the member, locked until the
	// transaction ends, so that tries at the member's password from it are
	// counted one after the other; ErrNotFound when it is another member's.
	GetForUpdate(ctx context.Context, memberID, id uuid.UUID) (Device, error)
	// SaveTries writes the count of wrong tries of a device the transaction
	// holds.
	SaveTries(ctx context.Context, id uuid.UUID, t Tries) error
	Create(ctx context.Context, d NewDevice) error
	// Rotate gives the device a new marker hash and label, and writes its last
	// use. Its count of wrong tries and its pause are cleared only when
	// clearTries is true, which only a sign-in whose password was right asks
	// for: a session replaced without a password keeps both.
	Rotate(ctx context.Context, id uuid.UUID, markerHash []byte, browser, system string, at time.Time, clearTries bool) error
	// Touch writes the last use of the device.
	Touch(ctx context.Context, id uuid.UUID, at time.Time) error
	// Current returns the member's devices last used after after, the one
	// used longest ago first.
	Current(ctx context.Context, memberID uuid.UUID, after time.Time) ([]DeviceRef, error)
	// Lock holds the devices, in id order, until the transaction ends.
	Lock(ctx context.Context, ids []uuid.UUID) error
	// LiveMarkers returns, of the marker hashes, those that belong to a
	// device last used after after. It does not say which member's.
	LiveMarkers(ctx context.Context, hashes [][]byte, after time.Time) ([][]byte, error)
	// Delete deletes devices outright, for housekeeping. Their sessions go
	// with them.
	Delete(ctx context.Context, ids []uuid.UUID) error
	// EndSessions deletes the sessions of the devices and says which ended.
	EndSessions(ctx context.Context, ids []uuid.UUID) ([]EndedSession, error)
	// ListForMember returns the member's devices last used after after, the
	// most recently used first, with whether each has a session that is still
	// on at now and was started after bornAfter, the absolute end of a session
	// counted back from now.
	ListForMember(ctx context.Context, memberID uuid.UUID, now, after, bornAfter time.Time) ([]DeviceListing, error)
	// Remove marks a device removed by its member, and erases its marker hash;
	// ErrNotFound when the member has no such device last used after after.
	Remove(ctx context.Context, memberID, id uuid.UUID, at, after time.Time) error
	// RemoveAllBut removes, as Remove does, every device of the member but
	// keep (uuid.Nil: none stays).
	RemoveAllBut(ctx context.Context, memberID, keep uuid.UUID, at time.Time) error
	// DeleteStale deletes at most limit devices not used after unusedSince,
	// passing over any that another transaction holds, and says how many.
	DeleteStale(ctx context.Context, unusedSince time.Time, limit int) (int64, error)
}
