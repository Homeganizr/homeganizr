package service

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The household of a demo. Everything in it is made up, and every date is
// counted from the day of the reset, so that it always looks lived in and
// nothing in it is late.
const (
	demoTimeZone = "Europe/London"
	demoLanguage = "en"
)

// The people of demoTask.who and by.
const (
	nobody = iota
	robin
	alex
	charlie
)

// demoPlace is a place with what is in it. The first level are the rooms.
type demoPlace struct {
	name   string
	items  []demoItem
	inside []demoPlace
}

type demoItem struct {
	name, notes string
	// quantity and minimum: 0 for not counted, or no minimum.
	quantity, minimum int
	// expiresIn is in days; 0 for no expiry date.
	expiresIn int
}

var demoPlaces = []demoPlace{
	{name: "Kitchen", items: []demoItem{{name: "Coffee machine", notes: "Descale it with the tablets from under the sink."}}, inside: []demoPlace{
		{name: "Fridge", items: []demoItem{
			{name: "Milk", quantity: 2, minimum: 1, expiresIn: 4},
			{name: "Eggs", quantity: 8, minimum: 4, expiresIn: 12},
			{name: "Yoghurt", quantity: 3, expiresIn: 2},
		}},
		{name: "Pantry", items: []demoItem{
			{name: "Coffee beans", notes: "The dark roast.", quantity: 1, minimum: 2},
			{name: "Rice", quantity: 2, minimum: 1, expiresIn: 300},
			{name: "Tinned tomatoes", quantity: 6, minimum: 3, expiresIn: 500},
			{name: "Olive oil", quantity: 1, minimum: 1},
		}},
		{name: "Under the sink", items: []demoItem{
			{name: "Dishwasher tablets", quantity: 4, minimum: 10},
			{name: "Bin bags", quantity: 20, minimum: 5},
			{name: "Water filter", quantity: 2, minimum: 1},
		}},
	}},
	{name: "Living room", items: []demoItem{{name: "Spare keys", notes: "In the blue bowl.", quantity: 2}}, inside: []demoPlace{
		{name: "Bookshelf", items: []demoItem{{name: "Library books", quantity: 3}, {name: "Board games"}}},
	}},
	{name: "Bathroom", inside: []demoPlace{
		{name: "Medicine cabinet", items: []demoItem{
			{name: "Plasters", quantity: 15, minimum: 5},
			{name: "Sun cream", quantity: 1, expiresIn: 45},
			{name: "Toothpaste", quantity: 2, minimum: 1},
		}},
	}},
	{name: "Bedroom", items: []demoItem{{name: "Winter duvet", notes: "In the box under the bed."}}},
	{name: "Garage", inside: []demoPlace{
		{name: "Tool shelf", items: []demoItem{
			{name: "Adjustable spanner"}, {name: "Drill", notes: "The bits are in the red case."}, {name: "Light bulbs", quantity: 5, minimum: 2},
		}},
	}},
	{name: "Garden", inside: []demoPlace{
		{name: "Shed", items: []demoItem{{name: "Watering can"}, {name: "Lawn mower"}, {name: "Plant food", quantity: 1, minimum: 1}}},
	}},
}

// demoTask is a task, as it stands on the day of the reset.
type demoTask struct {
	title, notes string
	schedule     schedule.Schedule
	at           string // time of day, "" for none
	who          int
	places       []string
	items        []string
	steps        []string
	ticked       int // how many of the steps are ticked, from the first
	// began is how many days ago the task was made.
	began int
	// done are the days it was done on, in days ago, the oldest first, and by
	// whom.
	done   []int
	by     []int
	paused bool
}

// demoTasks are the tasks of a household that is reset on today: at least one
// of every kind of schedule.
func demoTasks(today schedule.Date) []demoTask {
	oneOff := func(mode schedule.OneOffMode, in int) schedule.Schedule {
		s := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: mode}}
		if mode != schedule.NoDate {
			s.OneOff.Date = today.AddDays(in)
		}
		return s
	}
	after := func(every int, unit schedule.Unit, first int) schedule.Schedule {
		return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
			Interval: schedule.Interval{Every: every, Unit: unit}, FirstDue: today.AddDays(first),
		}}
	}
	calendar := func(c schedule.Calendar) schedule.Schedule {
		return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c}
	}
	friday := time.Friday
	return []demoTask{
		{
			title: "Water the plants", schedule: after(3, schedule.Days, -6), who: alex,
			places: []string{"Living room", "Bedroom"}, items: []string{"Watering can", "Plant food"},
			began: 6, done: []int{6, 3}, by: []int{alex, robin},
		},
		{
			title: "Take the bins out", at: "19:00", who: robin, places: []string{"Garden"}, items: []string{"Bin bags"},
			schedule: calendar(schedule.Calendar{
				Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{today.Weekday()}, From: today.AddDays(-14),
			}),
			began: 14, done: []int{14, 7}, by: []int{robin, charlie},
		},
		{
			title: "Clean the kitchen", schedule: after(1, schedule.Weeks, -14), places: []string{"Kitchen"},
			steps: []string{"Wipe the worktops", "Clean the hob", "Empty the crumb tray", "Mop the floor"}, ticked: 1,
			began: 14, done: []int{14, 7}, by: []int{charlie, alex},
		},
		{
			title: "Fix the dripping tap", notes: "The one on the left. A new washer should do it.",
			schedule: oneOff(schedule.ScheduledDay, 1), at: "10:30", who: robin,
			places: []string{"Bathroom"}, items: []string{"Adjustable spanner"},
		},
		{
			title: "Buy coffee and dishwasher tablets", schedule: oneOff(schedule.Deadline, 2),
			items: []string{"Coffee beans", "Dishwasher tablets"},
		},
		{
			title: "Take the library books back", schedule: oneOff(schedule.Deadline, 5), who: charlie,
			places: []string{"Bookshelf"}, items: []string{"Library books"},
		},
		{title: "Plan a weekend away", notes: "Somewhere by the sea?", schedule: oneOff(schedule.NoDate, 0)},
		{
			title: "Change the bed sheets", schedule: after(2, schedule.Weeks, -10), who: alex, places: []string{"Bedroom"},
			began: 10, done: []int{10}, by: []int{alex},
		},
		{
			title: "Test the smoke alarms", places: []string{"Kitchen", "Living room", "Bedroom"},
			schedule: calendar(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 1, DayOfMonth: 1, From: today}),
			steps:    []string{"Press the button", "Wipe off the dust"},
		},
		{
			title: "Clear out the fridge", places: []string{"Fridge"}, who: charlie,
			schedule: calendar(schedule.Calendar{Pattern: schedule.NthWeekday, Every: 1, Ordinal: schedule.Last, Weekday: &friday, From: today}),
		},
		{
			title: "Change the water filter", places: []string{"Kitchen"}, items: []string{"Water filter"},
			schedule: calendar(schedule.Calendar{Pattern: schedule.EveryInterval, Every: 2, Unit: schedule.Months, From: today.AddDays(9)}),
		},
		{
			title: "Mow the lawn", notes: "Paused until the grass grows again.", schedule: after(1, schedule.Weeks, 0), who: robin,
			places: []string{"Garden"}, items: []string{"Lawn mower"}, paused: true,
		},
		{
			title: "Put the new shelf up", schedule: oneOff(schedule.ScheduledDay, -1), who: charlie,
			places: []string{"Garage"}, items: []string{"Drill"}, began: 3, done: []int{1}, by: []int{charlie},
		},
	}
}

// demoTurn is one occurrence of a demo task: when it was due, and how many
// days ago it was done; the last one of a task that goes on is open.
type demoTurn struct {
	due  schedule.Date
	open bool
	ago  int
	by   int
}

// errDemoSeed is a demo task that does not go the way it is written: a
// mistake in demoTasks.
var errDemoSeed = errors.New("a task of the demo cannot be made")

// turns plays the task from the day it was made to today, with the engine
// that plays every task.
func (t demoTask) turns(today schedule.Date) ([]demoTurn, error) {
	engine := schedule.Task{Schedule: t.schedule, Policy: t.policy()}
	res, err := schedule.Create(engine, today.AddDays(-t.began))
	if err != nil {
		return nil, fmt.Errorf("%w: %s: %w", errDemoSeed, t.title, err)
	}
	var turns []demoTurn
	for i, ago := range t.done {
		if res.Open == nil {
			return nil, fmt.Errorf("%w: %s: nothing to do %d days ago", errDemoSeed, t.title, ago)
		}
		open := res.Open
		if res, err = schedule.Act(engine, open, open.Due, schedule.Done, today.AddDays(-ago)); err != nil {
			return nil, fmt.Errorf("%w: %s: %w", errDemoSeed, t.title, err)
		}
		if len(res.Closed) != 1 {
			return nil, fmt.Errorf("%w: %s: a turn was missed", errDemoSeed, t.title)
		}
		turns = append(turns, demoTurn{due: open.Due, ago: ago, by: t.by[i]})
	}
	if res.Open == nil {
		return turns, nil
	}
	if res, err = schedule.RollForward(engine, res.Open, today); err != nil {
		return nil, fmt.Errorf("%w: %s: %w", errDemoSeed, t.title, err)
	}
	if len(res.Closed) != 0 || res.Open == nil {
		return nil, fmt.Errorf("%w: %s: a turn was missed", errDemoSeed, t.title)
	}
	return append(turns, demoTurn{due: res.Open.Due, open: true}), nil
}

func (t demoTask) policy() schedule.MissPolicy {
	return policyFor(t.schedule, schedule.DefaultMissPolicy(t.schedule.Kind))
}

// seed writes the household into a database that Erase left empty.
func (d *Demo) seed(ctx context.Context, now time.Time) error {
	if err := d.Demo.CreateHousehold(ctx, demoTimeZone, now); err != nil {
		return err
	}
	w := demoWriter{Demo: d, now: now, people: slices.Clone(d.people), places: map[string]uuid.UUID{}, items: map[string]uuid.UUID{}}
	if err := w.members(ctx); err != nil {
		return err
	}
	home, err := uuid.NewV7()
	if err != nil {
		return fmt.Errorf("home id: %w", err)
	}
	name, key, err := newHomeName(demoLanguage)
	if err != nil {
		return err
	}
	if _, err := d.Places.CreateHome(ctx, home, name, key, now); err != nil {
		return err
	}
	if err := w.fill(ctx, home, demoPlaces); err != nil {
		return err
	}
	today, err := householdToday(store.Household{TimeZone: demoTimeZone}, now)
	if err != nil {
		return err
	}
	for _, t := range demoTasks(today) {
		if err := w.task(ctx, t, today); err != nil {
			return err
		}
	}
	return nil
}

// demoWriter writes one seed: the ids it gave, by name.
type demoWriter struct {
	*Demo
	now           time.Time
	people        []demoPerson
	places, items map[string]uuid.UUID
}

func (w *demoWriter) members(ctx context.Context) error {
	for i := range w.people {
		p := &w.people[i]
		var err error
		if p.id, err = uuid.NewV7(); err != nil {
			return fmt.Errorf("member id: %w", err)
		}
		if _, err := w.Members.Create(ctx, store.NewMember{
			ID: p.id, Name: p.name, Colour: MemberColours[i], Language: demoLanguage, Owner: i == 0, CreatedAt: w.now,
		}); err != nil {
			return err
		}
		if err := w.Credentials.Create(ctx, store.Credential{MemberID: p.id, Email: p.email, PasswordHash: p.passwordHash}, w.now); err != nil {
			return err
		}
	}
	return nil
}

func (w *demoWriter) fill(ctx context.Context, parent uuid.UUID, places []demoPlace) error {
	for _, p := range places {
		id, err := uuid.NewV7()
		if err != nil {
			return fmt.Errorf("place id: %w", err)
		}
		name, key, err := cleanPlaceName(p.name)
		if err != nil {
			return err
		}
		if _, err := w.Places.Create(ctx, store.NewPlace{ID: id, ParentID: parent, Name: name, NameKey: key, CreatedAt: w.now}); err != nil {
			return err
		}
		w.places[p.name] = id
		for _, item := range p.items {
			if err := w.item(ctx, id, item); err != nil {
				return err
			}
		}
		if err := w.fill(ctx, id, p.inside); err != nil {
			return err
		}
	}
	return nil
}

func (w *demoWriter) item(ctx context.Context, place uuid.UUID, in demoItem) error {
	id, err := uuid.NewV7()
	if err != nil {
		return fmt.Errorf("item id: %w", err)
	}
	item := store.Item{ID: id, PlaceID: place, Name: in.name, NameKey: itemNameKey(in.name), Notes: in.notes}
	if in.quantity > 0 {
		item.Quantity = &in.quantity
	}
	if in.minimum > 0 {
		item.Minimum = &in.minimum
	}
	if in.expiresIn > 0 {
		today, err := householdToday(store.Household{TimeZone: demoTimeZone}, w.now)
		if err != nil {
			return err
		}
		item.ExpiresOn = today.AddDays(in.expiresIn)
	}
	w.items[in.name] = id
	_, err = w.Items.Create(ctx, item, w.now)
	return err
}

// daysAgo is the time of day of the reset, on an earlier day.
func (w *demoWriter) daysAgo(n int) time.Time { return w.now.AddDate(0, 0, -n) }

func (w *demoWriter) task(ctx context.Context, t demoTask, today schedule.Date) error {
	turns, err := t.turns(today)
	if err != nil {
		return err
	}
	fields := store.TaskFields{Title: t.title, Notes: t.notes, Schedule: t.schedule, Policy: t.policy()}
	if t.at != "" {
		if fields.TimeOfDay, err = schedule.ParseTimeOfDay(t.at); err != nil {
			return err
		}
	}
	if t.who != nobody {
		fields.AssigneeID = &w.people[t.who-1].id
	}
	id, err := uuid.NewV7()
	if err != nil {
		return fmt.Errorf("task id: %w", err)
	}
	made := w.daysAgo(t.began)
	if _, err := w.Tasks.Create(ctx, id, fields, made); err != nil {
		return err
	}
	owner := w.people[0].id
	if places, err := named(w.places, t.places); err != nil {
		return err
	} else if err := w.Tasks.SetPlaces(ctx, id, places, owner, made); err != nil {
		return err
	}
	if items, err := named(w.items, t.items); err != nil {
		return err
	} else if err := w.Tasks.SetItems(ctx, id, items, owner, made); err != nil {
		return err
	}
	steps := make([]store.TaskStep, len(t.steps))
	for i, text := range t.steps {
		steps[i].Text = text
		if steps[i].ID, err = uuid.NewV7(); err != nil {
			return fmt.Errorf("step id: %w", err)
		}
	}
	if err := w.Tasks.SetSteps(ctx, id, steps, owner, made); err != nil {
		return err
	}
	open, err := w.play(ctx, id, turns, made, today)
	if err != nil {
		return err
	}
	for _, step := range steps[:t.ticked] {
		if err := w.Occurrences.SetTicked(ctx, open, step.ID, true, w.now); err != nil {
			return err
		}
	}
	if !t.paused {
		return nil
	}
	if err := w.Occurrences.Close(ctx, open.ID, store.Action{State: schedule.Discarded, On: today, By: &owner, At: w.now}); err != nil {
		return err
	}
	_, err = w.Tasks.Pause(ctx, id, w.now)
	return err
}

// play stores the turns of the task, each done one opening the next, and
// returns the last.
func (w *demoWriter) play(ctx context.Context, task uuid.UUID, turns []demoTurn, made time.Time, today schedule.Date) (store.Occurrence, error) {
	var last store.Occurrence
	opened := made
	for i, turn := range turns {
		id, err := uuid.NewV7()
		if err != nil {
			return store.Occurrence{}, fmt.Errorf("occurrence id: %w", err)
		}
		if i == 0 {
			last, err = w.Occurrences.Open(ctx, id, task, turn.due, opened)
		} else {
			last, err = w.Occurrences.OpenNext(ctx, id, task, last.ID, turn.due, opened)
		}
		if err != nil {
			return store.Occurrence{}, err
		}
		if turn.open {
			break
		}
		opened = w.daysAgo(turn.ago)
		if err := w.Occurrences.Close(ctx, id, store.Action{State: schedule.Done, On: today.AddDays(-turn.ago), By: &w.people[turn.by-1].id, At: opened}); err != nil {
			return store.Occurrence{}, err
		}
	}
	return last, nil
}

// named are the ids of the names.
func named(ids map[string]uuid.UUID, names []string) ([]uuid.UUID, error) {
	out := make([]uuid.UUID, 0, len(names))
	for _, name := range names {
		id, ok := ids[name]
		if !ok {
			return nil, fmt.Errorf("%w: there is no %s", errDemoSeed, name)
		}
		out = append(out, id)
	}
	return out, nil
}
