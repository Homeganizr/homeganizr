package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// householdKey is the primary key that holds the server to one household.
const householdKey = "household_pkey"

// HouseholdRepository stores the household and its settings.
type HouseholdRepository struct{}

func NewHouseholdRepository() *HouseholdRepository { return &HouseholdRepository{} }

func (r *HouseholdRepository) Exists(ctx context.Context) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	return q.HouseholdExists(ctx)
}

func (r *HouseholdRepository) Create(ctx context.Context, h store.Household) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateHousehold(ctx, gen.CreateHouseholdParams(h))
	if uniqueViolation(err, householdKey) {
		return store.ErrHouseholdExists
	}
	return err
}

func (r *HouseholdRepository) Get(ctx context.Context) (store.Household, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Household{}, err
	}
	h, err := q.GetHousehold(ctx)
	return store.Household(h), notFound(err)
}

func (r *HouseholdRepository) HoldShared(ctx context.Context) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.HoldHousehold(ctx)
	return notFound(err)
}

func (r *HouseholdRepository) SetTimeZone(ctx context.Context, timeZone string, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.SetHouseholdTimeZone(ctx, gen.SetHouseholdTimeZoneParams{TimeZone: timeZone, Now: at})
}

func (r *HouseholdRepository) RollForwardIsDue(ctx context.Context, now time.Time) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	return q.IsRollForwardDue(ctx, now)
}

func (r *HouseholdRepository) SetRollForwardAt(ctx context.Context, at time.Time, timeZone string) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.SetRollForwardAt(ctx, gen.SetRollForwardAtParams{At: at, TimeZone: timeZone})
	return n > 0, err
}

func (r *HouseholdRepository) PutOffRollForward(ctx context.Context, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.PutOffRollForward(ctx, at)
}

func (r *HouseholdRepository) GetAgentSettings(ctx context.Context) (store.AgentSettings, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.AgentSettings{}, err
	}
	row, err := q.GetAgentSettings(ctx)
	return agentSettingsFromRow(row), notFound(err)
}

func (r *HouseholdRepository) UpdateAgentSettings(ctx context.Context, change store.AgentSettingsChange) (store.AgentSettings, bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.AgentSettings{}, false, err
	}
	// Never nil: a NULL list would switch every tool back on (t <> ALL
	// (NULL) is never true).
	row, err := q.UpdateAgentSettings(ctx, gen.UpdateAgentSettingsParams{
		Enabled: change.Enabled, SwitchOff: append([]string{}, change.SwitchOff...), SwitchOn: append([]string{}, change.SwitchOn...),
	})
	if errors.Is(err, pgx.ErrNoRows) {
		// No row written: the change would leave everything as it is (or
		// there is no household, which the read below reports).
		st, err := r.GetAgentSettings(ctx)
		return st, false, err
	}
	if err != nil {
		return store.AgentSettings{}, false, err
	}
	return agentSettingsFromRow(gen.GetAgentSettingsRow(row)), true, nil
}

func agentSettingsFromRow(row gen.GetAgentSettingsRow) store.AgentSettings {
	return store.AgentSettings{Enabled: row.AgentAccessEnabled, DisabledTools: row.AgentDisabledTools, Version: row.AgentSettingsVersion}
}
