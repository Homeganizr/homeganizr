package service_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

func itemIDs(items []service.LocatedItem) []uuid.UUID {
	out := []uuid.UUID{}
	for _, item := range items {
		out = append(out, item.ID)
	}
	return out
}

// things adds n current items.
func (f tasksFixture) things(n int) []uuid.UUID {
	ids := make([]uuid.UUID, n)
	for i := range ids {
		ids[i] = uuid.New()
		f.repo.things[ids[i]] = true
	}
	return ids
}

func TestTheItemsOfATask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	items := f.things(service.MaxTaskItems + 1)
	in := func(ids ...uuid.UUID) service.TaskInput {
		return service.TaskInput{Title: "Filters", Schedule: noDate(), ItemIDs: &ids}
	}

	bare, err := f.svc.Create(ctx, service.TaskInput{Title: "Bare", Schedule: noDate()})
	require.NoError(t, err)
	assert.Empty(t, bare.Items)

	full := items[:service.MaxTaskItems]
	task, err := f.svc.Create(ctx, in(append([]uuid.UUID{full[0], full[0]}, full...)...))
	require.NoError(t, err, "a repeated id counts once")
	assert.ElementsMatch(t, full, itemIDs(task.Items))

	for name, tc := range map[string]struct {
		in   service.TaskInput
		want error
	}{
		"one too many": {in(items...), service.ErrTooManyTaskItems},
		"unknown":      {in(full[0], uuid.New()), service.ErrTaskItemNotFound},
	} {
		_, err = f.svc.Create(ctx, tc.in)
		require.ErrorIs(t, err, tc.want, name)
		_, err = f.svc.Update(ctx, bare.ID, tc.in)
		require.ErrorIs(t, err, tc.want, name)
	}

	kept, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Other", Schedule: noDate()})
	require.NoError(t, err)
	assert.ElementsMatch(t, full, itemIDs(kept.Items), "an edit that does not name items keeps them")
	replaced, err := f.svc.Update(ctx, task.ID, in(items[20], full[0]))
	require.NoError(t, err)
	assert.ElementsMatch(t, []uuid.UUID{items[20], full[0]}, itemIDs(replaced.Items))
	read, err := f.svc.Get(ctx, task.ID)
	require.NoError(t, err)
	assert.Equal(t, replaced.Items, read.Items)
	cleared, err := f.svc.Update(ctx, task.ID, in())
	require.NoError(t, err)
	assert.Empty(t, cleared.Items)
}

// Everything an item is shown with is read in the snapshot that is answered,
// the one taken after the household was brought up to date.
func TestAnItemsTasksAreReadInTheSnapshotAnswered(t *testing.T) {
	f, ctx := newTasksFixture(t)
	items := f.things(1)
	daily := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{Pattern: schedule.EveryInterval, Every: 1, Unit: schedule.Days, From: day(6)}}
	_, err := f.svc.Create(ctx, service.TaskInput{Title: "Daily", Schedule: daily, Policy: schedule.AutoDiscard, ItemIDs: &items})
	require.NoError(t, err)
	f.clock.Advance(48 * time.Hour)

	var reads []int64
	tasks, more, err := f.svc.NamingItem(ctx, items[0], func(ctx context.Context) error {
		reads = append(reads, snapshotOf(ctx))
		return nil
	})
	require.NoError(t, err)
	assert.False(t, more)
	require.Len(t, tasks, 1)
	assert.Equal(t, service.NextToday, tasks[0].Next, "the day that passed is gone")
	assert.True(t, tasks[0].Date.IsZero())
	require.Len(t, reads, 2)
	assert.NotEqual(t, reads[0], reads[1])
	assert.NotContains(t, reads, int64(0))

	boom := errors.New("boom")
	_, _, err = f.svc.NamingItem(ctx, items[0], func(context.Context) error { return boom })
	require.ErrorIs(t, err, boom)
	_, _, err = f.svc.NamingItem(t.Context(), items[0], func(context.Context) error { return nil })
	assert.Error(t, err, "nobody is signed in")
}
