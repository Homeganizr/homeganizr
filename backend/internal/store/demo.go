package store

import (
	"context"
	"errors"
	"time"
)

var (
	// ErrNotDemo: the database holds a household that no demo server created.
	ErrNotDemo = errors.New("the household is not a demo's")
	// ErrDemoBusy: the household is in use, and could not be had for a reset
	// within a few seconds. Nothing was changed; trying again later is right.
	ErrDemoBusy = errors.New("the demo household is busy")
)

// DemoRepository stores what makes a household a demo's: the mark it is
// created with, which nothing sets later.
type DemoRepository interface {
	// Lock makes the resets of several servers take turns until the
	// transaction ends. A reset takes it first.
	Lock(ctx context.Context) error
	// SeededAt returns when the demo's household was filled. ErrNotFound when
	// there is no household, ErrNotDemo when it is not a demo's.
	SeededAt(ctx context.Context) (time.Time, error)
	// CreateHousehold creates the household with the mark of a demo, filled at
	// at. ErrHouseholdExists as HouseholdRepository.Create.
	CreateHousehold(ctx context.Context, timeZone string, at time.Time) error
	// Erase deletes the demo's household with everything in it, sessions
	// included, and leaves the files of its pictures to be erased. The database
	// itself refuses another household (ErrNotDemo). ErrDemoBusy when requests
	// in progress did not leave it in time: the transaction is then over.
	Erase(ctx context.Context) error
}
