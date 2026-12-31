package service

import (
	"context"
	"log/slog"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// HouseholdService changes what belongs to the household as a whole (docs/product.md,
// "The household"). For now that is its time zone, which only the owner changes.
type HouseholdService struct {
	// Tasks brings the household's tasks up to date after a change of day, by
	// the same walk as the roll-forward job and Now. It also holds the clock,
	// the repositories, the transactor, the live events and the writes limit.
	Tasks *TaskService
	// Members is where the owner is read.
	Members store.MemberRepository
}

// ChangeTimeZone sets the household's time zone and returns the household as
// it now is. Owner only (ErrNotOwner); a name the server cannot load is
// ErrInvalidTimeZone, and the zone the household already has changes nothing
// and tells nobody.
//
// Dates and times stay as written: no task or occurrence is touched here. Only
// "today" moves, and the one code that acts on it is the roll-forward walk, so
// the zone and the household's roll_forward_at are written in one transaction
// (the household is due at once), then the walk runs now: when the new zone is
// on a later day the days in between end exactly as at midnight; when it is on
// the earlier day nothing is due, and nothing that left a list returns. The
// walk decides from the occurrences' dates alone, so a day that is rolled
// twice ends nothing twice. Afterwards roll_forward_at is moved to the next day
// start of the new zone, earlier or later than before.
//
// The change is committed before the walk. A walk that cannot run (another one
// is busy, the connection fails) is logged and left to the roll-forward job
// and Now, which find the household due: the answer is still the new zone.
func (s *HouseholdService) ChangeTimeZone(ctx context.Context, zone string) (store.Household, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Household{}, errNotSignedIn
	}
	t := s.Tasks
	if err := t.allow(ctx, id.MemberID); err != nil {
		return store.Household{}, err
	}
	var h store.Household
	var changed bool
	err := t.Tx.Do(ctx, func(ctx context.Context) error {
		if _, err := requireOwner(ctx, s.Members); err != nil {
			return err
		}
		if !ValidTimeZone(zone) {
			return ErrInvalidTimeZone
		}
		var err error
		if h, err = t.Households.Get(ctx); err != nil {
			return err
		}
		if h.TimeZone == zone {
			return nil
		}
		if err := t.Households.SetTimeZone(ctx, zone, t.now()); err != nil {
			return err
		}
		h.TimeZone, changed = zone, true
		// After the household's row: see MemberRepository.HoldOwner.
		return holdOwner(ctx, s.Members, id.MemberID)
	})
	if err != nil {
		return store.Household{}, err
	}
	if !changed {
		return h, nil
	}
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelInfo, "household time zone changed", slog.String(observability.KeyMemberID, id.MemberID.String()))
	if t.Events != nil {
		t.Events.Publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeHouseholdChanged})
	}

	moved, err := t.bringUpToDate(ctx)
	if err != nil {
		log.LogAttrs(ctx, slog.LevelWarn, "tasks not brought up to date after a time zone change; the household stays due", observability.Err(err))
	}
	if moved == 0 {
		// The walk tells the screens when it changed something. The new zone
		// can still change what Now, Upcoming and All tasks show (today), so
		// the lists are read again either way.
		t.publish(ctx)
	}
	return h, nil
}
