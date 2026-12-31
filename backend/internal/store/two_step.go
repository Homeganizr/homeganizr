package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// TwoStep is a member's two-step sign-in: on, or a set-up that waits for its
// first code.
type TwoStep struct {
	MemberID uuid.UUID
	// Secret is what the member's authenticator app makes its codes from. It
	// never goes to a log, an event or an answer, but for the answer of the
	// set-up that made it.
	Secret []byte
	// ExpiresAt is when a set-up runs out; nil once it is on.
	ExpiresAt *time.Time
	// ConfirmedAt is when it was turned on; nil for a set-up.
	ConfirmedAt *time.Time
	// LastStep is the time step of the last code that was accepted.
	LastStep int64
	// WrongCodes is how many wrong codes of the app were given since the last
	// right one, and CodesWaitUntil when the next one is looked at.
	WrongCodes     int
	CodesWaitUntil *time.Time
}

// SecondStep is a sign-in whose password was right and that waits for a code.
type SecondStep struct {
	MemberID uuid.UUID
	// DeviceID is the remembered device the password was given from, if any.
	DeviceID *uuid.UUID
	// Failures is how many wrong codes were given with it.
	Failures  int
	ExpiresAt time.Time
}

// NewSecondStep is one to store: of the two values the browser holds, only the
// hashes.
type NewSecondStep struct {
	ProofHash, CookieHash []byte
	MemberID              uuid.UUID
	DeviceID              *uuid.UUID
	At, ExpiresAt         time.Time
}

// TwoStepRepository stores the two-step sign-in of the members, their recovery
// codes (hashes only) and the sign-ins that wait for a code. A write holds the
// member's row first (MemberRepository.HoldExclusive), so that no code is
// accepted twice and no session starts beside a change.
type TwoStepRepository interface {
	// PutSetup stores a set-up in place of the member's earlier one;
	// ErrNotFound when two-step sign-in is on already.
	PutSetup(ctx context.Context, memberID uuid.UUID, secret []byte, at, expires time.Time) error
	// Get returns what the member has, a set-up that ran out too, or
	// ErrNotFound.
	Get(ctx context.Context, memberID uuid.UUID) (TwoStep, error)
	// Confirm turns the member's set-up on, with the step of the code that
	// did it. ErrNotFound when there is no set-up.
	Confirm(ctx context.Context, memberID uuid.UUID, step int64, at time.Time) error
	// UseCode writes step as the last one accepted, and starts the count of
	// wrong codes again; ErrNotFound when it is not after the last one, or when
	// it is not on.
	UseCode(ctx context.Context, memberID uuid.UUID, step int64) error
	// SaveWrongCodes writes the count of wrong codes and until when the next
	// one waits, if it does; ErrNotFound when it is not on.
	SaveWrongCodes(ctx context.Context, memberID uuid.UUID, wrong int, until *time.Time) error
	// Delete deletes the two-step sign-in of a member who has it on, with
	// their recovery codes and the sign-ins that wait, and says whether it
	// was on.
	Delete(ctx context.Context, memberID uuid.UUID) (bool, error)
	// DropWaiting deletes what the member's password began and a code has not
	// finished: a set-up, and the sign-ins that wait.
	DropWaiting(ctx context.Context, memberID uuid.UUID) error
	// ListOn returns the members who have it on.
	ListOn(ctx context.Context) ([]uuid.UUID, error)
	// ReplaceRecoveryCodes stores these in place of all the member has.
	ReplaceRecoveryCodes(ctx context.Context, memberID uuid.UUID, hashes [][]byte) error
	// UseRecoveryCode deletes the code, and says whether the member had it.
	UseRecoveryCode(ctx context.Context, memberID uuid.UUID, hash []byte) (bool, error)
	CountRecoveryCodes(ctx context.Context, memberID uuid.UUID) (int, error)
	// CreateSecondStep stores a sign-in that waits, and deletes the member's
	// that ran out.
	CreateSecondStep(ctx context.Context, s NewSecondStep) error
	// GetSecondStep returns the sign-in that both values belong to, run out or
	// not, or ErrNotFound.
	GetSecondStep(ctx context.Context, proofHash, cookieHash []byte) (SecondStep, error)
	// FailSecondStep counts a wrong code and says how many there were.
	FailSecondStep(ctx context.Context, proofHash []byte) (int, error)
	// DeleteSecondStep ends the sign-in; ErrNotFound when it is gone.
	DeleteSecondStep(ctx context.Context, proofHash []byte) error
	// DeleteExpiredSetups and DeleteExpiredSecondSteps delete at most limit
	// that have run out at now, passing over any that another transaction
	// holds, and say how many.
	DeleteExpiredSetups(ctx context.Context, now time.Time, limit int) (int64, error)
	DeleteExpiredSecondSteps(ctx context.Context, now time.Time, limit int) (int64, error)
}
