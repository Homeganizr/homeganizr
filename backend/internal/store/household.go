package store

import (
	"context"
	"errors"
	"time"
)

// Household is the one household of the server. It has no name of its own.
type Household struct {
	TimeZone  string // an IANA time zone name
	CreatedAt time.Time
}

// HouseholdRepository stores the household and its settings.
type HouseholdRepository interface {
	// Exists reports whether the server has its household.
	Exists(ctx context.Context) (bool, error)
	// Create returns ErrHouseholdExists when the server has its household
	// already; of two at once, the second waits for the first. The tasks are
	// due to be brought up to date at once.
	Create(ctx context.Context, h Household) error
	Get(ctx context.Context) (Household, error)
	// HoldShared takes the household's row FOR SHARE until the transaction
	// ends. A change of the time zone writes the row, so it takes turns with
	// the holder. A member who joins holds it before the member is inserted, so
	// the version of the member's Me names one state of member and zone.
	HoldShared(ctx context.Context) error
	// SetTimeZone changes the time zone and, in the same statement, makes the
	// tasks due to be brought up to date at at: the day it is may have
	// changed. Neither task nor occurrence is touched. The caller has checked
	// the name and that the member is the owner.
	SetTimeZone(ctx context.Context, timeZone string, at time.Time) error
	// RollForwardIsDue reports whether the time to bring the tasks up to date
	// has come. False while there is no household.
	RollForwardIsDue(ctx context.Context, now time.Time) (bool, error)
	// SetRollForwardAt records when the tasks are next to be brought up to
	// date: the start of the next day in timeZone, the zone the caller read.
	// It writes only while the household still has that zone, and says whether
	// it did: false means the zone was changed meanwhile and the tasks stay
	// due.
	SetRollForwardAt(ctx context.Context, at time.Time, timeZone string) (bool, error)
	// PutOffRollForward makes the tasks due again only at at, after bringing
	// them up to date failed.
	PutOffRollForward(ctx context.Context, at time.Time) error
	// GetAgentSettings returns the household's limits on agents.
	GetAgentSettings(ctx context.Context) (AgentSettings, error)
	// UpdateAgentSettings applies a change to the household's limits on
	// agents in one statement, against the limits as they are when it writes,
	// so two changes at once never undo each other. It returns the limits as
	// they now are, and whether the change changed anything: the version
	// grows only then.
	UpdateAgentSettings(ctx context.Context, change AgentSettingsChange) (AgentSettings, bool, error)
}

// ErrCommitOutcomeUnknown means a commit was attempted and the caller
// cannot assume that the database rolled back.
var ErrCommitOutcomeUnknown = errors.New("transaction commit outcome is unknown")
