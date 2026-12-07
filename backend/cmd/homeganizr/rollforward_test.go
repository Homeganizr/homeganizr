package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Tasks brought up to date as days turn ("rolled forward"), through the app
// as serve wires it, against PostgreSQL. Nothing moves the clock but the
// tests: the app stack's clock is set to the moments that matter.

// set puts the clock at t.
func (c *clock) set(t time.Time) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = t
}

// rollForward runs the roll-forward job once, as its ticker does.
//
// The job finds the households to visit by the database's clock, which the
// tests cannot move; the app's clock, which they do move, decides what the
// visit changes. Before the job runs, the households whose time has come by
// the app's clock are made due by the database's too, as they would be if
// both clocks agreed.
func (s appStack) rollForward(t *testing.T) {
	t.Helper()
	_, err := s.admin.Exec(t.Context(), `UPDATE households SET roll_forward_at = '-infinity' WHERE roll_forward_at <= $1 AND roll_forward_at > now()`, s.clock.Now())
	require.NoError(t, err)
	s.rollForwarder.RunOnce(observability.WithLogger(t.Context(), s.logger))
}

// signIn signs the member in again (after a jump of the clock beyond their
// session's end) and returns their API.
func (s appStack) signIn(t *testing.T, email string) tasksAPI {
	t.Helper()
	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, testPassword))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	c := sessionCookie(rec)
	require.NotNil(t, c)
	return tasksAPI{s, c}
}

// householdIn creates a household in the time zone and returns its first
// member's API.
func (s appStack) householdIn(t *testing.T, email, zone string) tasksAPI {
	t.Helper()
	c := sessionCookie(s.completeSignup(t, "Ada", email, testPassword, zone, "en"))
	require.NotNil(t, c)
	return tasksAPI{s, c}
}

// calendarBody is a task that repeats on the calendar: every day, counted
// from from, unless rule says otherwise. policy and end are left out when
// empty.
func calendarBody(t *testing.T, title, from string, rule map[string]any, policy, end string) string {
	t.Helper()
	if rule == nil {
		rule = map[string]any{"pattern": "interval", "every": 1, "unit": "days"}
	}
	sch := map[string]any{"kind": "calendar", "from": from, "rule": rule}
	if end != "" {
		sch["end"] = end
	}
	body := map[string]any{"title": title, "schedule": sch}
	if policy != "" {
		body["miss_policy"] = policy
	}
	b, err := json.Marshal(body)
	require.NoError(t, err)
	return string(b)
}

// withPolicy adds a miss policy to a task's JSON.
func withPolicy(t *testing.T, body, policy string) string {
	t.Helper()
	var m map[string]any
	require.NoError(t, json.Unmarshal([]byte(body), &m))
	m["miss_policy"] = policy
	b, err := json.Marshal(m)
	require.NoError(t, err)
	return string(b)
}

// occRow is an occurrence as the database holds it.
type occRow struct {
	ID, State, Due, ActedOn string // dates as YYYY-MM-DD, "" for none
	ByMember                bool
}

// occurrenceRows are the task's occurrences, in the order they were created,
// read as the database's owner.
func (s appStack) occurrenceRows(t *testing.T, task string) []occRow {
	t.Helper()
	rows, err := s.admin.Query(t.Context(), `
		SELECT id::text, state, COALESCE(due::text, ''), COALESCE(acted_on::text, ''), acted_by IS NOT NULL
		FROM occurrences WHERE task_id = $1 ORDER BY created_at, id`, task)
	require.NoError(t, err)
	defer rows.Close()
	var out []occRow
	for rows.Next() {
		var r occRow
		require.NoError(t, rows.Scan(&r.ID, &r.State, &r.Due, &r.ActedOn, &r.ByMember))
		out = append(out, r)
	}
	require.NoError(t, rows.Err())
	return out
}

// openRow is the task's open occurrence; the zero row when it has none.
func openRow(rows []occRow) occRow {
	for _, r := range rows {
		if r.State == "open" {
			return r
		}
	}
	return occRow{}
}

func countState(rows []occRow, state string) int {
	n := 0
	for _, r := range rows {
		if r.State == state {
			n++
		}
	}
	return n
}

// householdID is the household of the API's member.
func (a tasksAPI) householdID(t *testing.T) string {
	t.Helper()
	return decodeMe(t, a.do(t, http.MethodGet, "/api/v1/me", "")).Household.Id.String()
}

// rollForwardAt is when the household is next to be brought up to date.
func (s appStack) rollForwardAt(t *testing.T, household string) time.Time {
	t.Helper()
	var at time.Time
	require.NoError(t, s.admin.QueryRow(t.Context(), `SELECT roll_forward_at FROM households WHERE id = $1`, household).Scan(&at))
	return at
}

// localDate is the date at t in zone, as YYYY-MM-DD.
func localDate(t time.Time, loc *time.Location) string { return t.In(loc).Format(time.DateOnly) }

// daysBetween counts the days from a to b, both YYYY-MM-DD.
func daysBetween(t *testing.T, a, b string) int {
	t.Helper()
	x, err := time.Parse(time.DateOnly, a)
	require.NoError(t, err)
	y, err := time.Parse(time.DateOnly, b)
	require.NoError(t, err)
	return int(y.Sub(x).Hours() / 24)
}

// firstMomentOf finds, minute by minute, the first moment whose date in loc
// is d: what "the start of the day" means, worked out without the app's
// code.
func firstMomentOf(t *testing.T, d string, loc *time.Location) time.Time {
	t.Helper()
	day, err := time.Parse(time.DateOnly, d)
	require.NoError(t, err)
	m := day.Add(-36 * time.Hour) // well before, in any zone
	for localDate(m, loc) != d {
		m = m.Add(time.Minute)
	}
	return m
}

// dailyHousehold is a household with one task that repeats every day on the
// calendar and auto-discards (its kind's default), created on day0.
type dailyHousehold struct {
	api       tasksAPI
	loc       *time.Location
	household string
	task      string
	day0      string
}

func (s appStack) dailyHousehold(t *testing.T, email, zone string) dailyHousehold {
	t.Helper()
	loc, err := time.LoadLocation(zone)
	require.NoError(t, err)
	api := s.householdIn(t, email, zone)
	day0 := localDate(s.clock.Now(), loc)
	task := api.create(t, calendarBody(t, "Feed the cat", "2026-01-01", nil, "", ""))
	return dailyHousehold{api: api, loc: loc, household: api.householdID(t), task: task.ID, day0: day0}
}

// check asserts the household is exactly up to date at the clock: its open
// occurrence is today's, one occurrence expired on each earlier day, by
// nobody, on its own date, and its next visit is when its next day starts.
func (h dailyHousehold) check(t *testing.T, s appStack, msg string) {
	t.Helper()
	now := s.clock.Now()
	today := localDate(now, h.loc)
	rows := s.occurrenceRows(t, h.task)
	assert.Equal(t, today, openRow(rows).Due, "%s: %s at %s", msg, h.loc, now)
	assert.Equal(t, daysBetween(t, h.day0, today), countState(rows, "expired"), "%s: %s at %s, one expired per day", msg, h.loc, now)
	for _, r := range rows {
		if r.State == "expired" {
			assert.Equal(t, r.Due, r.ActedOn, "an expired occurrence is recorded on its own date")
			assert.False(t, r.ByMember, "nobody expires an occurrence")
		}
	}
	next := firstMomentOf(t, time.Date(now.In(h.loc).Year(), now.In(h.loc).Month(), now.In(h.loc).Day()+1, 12, 0, 0, 0, time.UTC).Format(time.DateOnly), h.loc)
	assert.True(t, next.Equal(s.rollForwardAt(t, h.household)), "%s: %s next visit %s, want %s", msg, h.loc, s.rollForwardAt(t, h.household), next)
}

// At one instant, households in different zones are on different days, and
// each turns at its own midnight: just before it nothing changes, just after
// it yesterday's occurrence has expired and today's is open.
func TestTheDayTurnsAtEachHouseholdsMidnight(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	// The clock: 2026-12-05 09:00 UTC. In Kiritimati (UTC+14) it is 23:00 on
	// the 5th, in Pago Pago (UTC-11) 22:00 on the 4th.
	var hs []dailyHousehold
	for i, zone := range []string{"Pacific/Kiritimati", "Pacific/Pago_Pago", "Asia/Kathmandu", "Asia/Kolkata", "Europe/Paris"} {
		hs = append(hs, s.dailyHousehold(t, fmt.Sprintf("h%d@example.com", i), zone))
	}
	var turns []time.Time
	for _, h := range hs {
		d, err := time.Parse(time.DateOnly, h.day0)
		require.NoError(t, err)
		turns = append(turns, time.Date(d.Year(), d.Month(), d.Day()+1, 0, 0, 0, 0, h.loc))
	}
	// The same instant on both sides of midnight: 2026-12-06 10:30 UTC is
	// 00:30 on the 7th in Kiritimati and 23:30 on the 5th in Pago Pago.
	same := time.Date(2026, 12, 6, 10, 30, 0, 0, time.UTC)
	turns = append(turns, same, time.Date(2026, 12, 6, 11, 0, 0, 0, time.UTC))
	slices.SortFunc(turns, func(a, b time.Time) int { return a.Compare(b) })

	s.rollForward(t)
	for _, h := range hs {
		h.check(t, s, "at creation")
	}
	for _, turn := range turns {
		for _, at := range []time.Time{turn.Add(-time.Second), turn} {
			s.clock.set(at)
			s.rollForward(t)
			for _, h := range hs {
				h.check(t, s, "after the job")
			}
		}
	}
	s.clock.set(same)
	assert.Equal(t, "2026-12-07", localDate(same, hs[0].loc))
	assert.Equal(t, "2026-12-05", localDate(same, hs[1].loc))

	assert.NotContains(t, s.logs.Text(), "Feed the cat", "no title in the log")
	summary := s.logs.Find("tasks rolled forward")
	require.NotEmpty(t, summary)
	last := summary[len(summary)-1]
	assert.Contains(t, last.Attrs, "duration_ms")
	assert.Contains(t, last.Attrs, "households")
	assert.Contains(t, last.Attrs, "tasks")
	assert.Empty(t, s.logs.Find("bringing a household's tasks up to date failed"))
}

// Across both changes of daylight-saving time, and in zones whose clocks
// jump at midnight (so that one midnight never happens, or happens twice),
// each day turns exactly once, at its first moment.
func TestTheDayTurnsOnceAcrossDaylightSavingChanges(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	windows := []struct {
		start string // the day before the change, at noon in the zone
		zones []string
	}{
		{"2026-03-07", []string{"America/New_York", "America/Havana"}}, // spring; Havana skips midnight
		{"2026-03-28", []string{"Europe/Paris"}},
		{"2026-04-23", []string{"Africa/Cairo"}}, // spring; Cairo skips midnight
		{"2026-10-24", []string{"Europe/Paris"}},
		{"2026-10-29", []string{"Africa/Cairo"}},                       // autumn; 23:00 to midnight twice
		{"2026-10-31", []string{"America/New_York", "America/Havana"}}, // autumn; Havana has midnight twice
	}
	n := 0
	for _, w := range windows {
		// Earlier windows' households are left out of the job from here on.
		_, err := s.admin.Exec(t.Context(), `UPDATE households SET roll_forward_at = 'infinity'`)
		require.NoError(t, err)
		var hs []dailyHousehold
		var turns []time.Time
		for _, zone := range w.zones {
			loc, err := time.LoadLocation(zone)
			require.NoError(t, err)
			d, err := time.Parse(time.DateOnly, w.start)
			require.NoError(t, err)
			s.clock.set(time.Date(d.Year(), d.Month(), d.Day(), 12, 0, 0, 0, loc))
			n++
			hs = append(hs, s.dailyHousehold(t, fmt.Sprintf("dst%d@example.com", n), zone))
			for i := 1; i <= 2; i++ {
				turns = append(turns, firstMomentOf(t, d.AddDate(0, 0, i).Format(time.DateOnly), loc))
			}
		}
		slices.SortFunc(turns, func(a, b time.Time) int { return a.Compare(b) })
		start := turns[0].Add(-2 * time.Hour)
		var moments []time.Time
		for m := start; m.Before(turns[len(turns)-1].Add(2 * time.Hour)); m = m.Add(30 * time.Minute) {
			moments = append(moments, m)
		}
		for _, turn := range turns {
			moments = append(moments, turn.Add(-time.Second), turn, turn.Add(time.Second))
		}
		slices.SortFunc(moments, func(a, b time.Time) int { return a.Compare(b) })
		for _, m := range moments {
			s.clock.set(m)
			s.rollForward(t)
			for _, h := range hs {
				h.check(t, s, "walking through "+w.start)
			}
		}
	}
	// The moments the days started, as stored, for the zones whose clocks
	// jump at midnight: Havana's 8 March 2026 starts at 01:00 CDT (05:00
	// UTC), Cairo's 24 April 2026 at 01:00 EEST (22:00 UTC the day before).
	havana, err := time.LoadLocation("America/Havana")
	require.NoError(t, err)
	assert.Equal(t, time.Date(2026, 3, 8, 5, 0, 0, 0, time.UTC), firstMomentOf(t, "2026-03-08", havana).UTC())
	cairo, err := time.LoadLocation("Africa/Cairo")
	require.NoError(t, err)
	assert.Equal(t, time.Date(2026, 4, 23, 22, 0, 0, 0, time.UTC), firstMomentOf(t, "2026-04-24", cairo).UTC())
}

// After a long absence each task is brought up to date in one step,
// following its policy; missed occurrences are recorded for the last 366
// days only, and an occurrence that stays until handled never expires.
func TestALongAbsenceIsCaughtUpInOneStep(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")} // Europe/Paris, today 2026-12-05
	cal := api.create(t, calendarBody(t, "Calendar, auto", "2026-12-01", nil, "", ""))
	calStays := api.create(t, calendarBody(t, "Calendar, stays", "2026-12-01", nil, "stays_until_handled", ""))
	afterAuto := api.create(t, withPolicy(t, repeatingBody(t, "After, auto", 1, "days", "2026-12-05", ""), "auto_discard"))
	afterStays := api.create(t, repeatingBody(t, "After, stays", 1, "days", "2026-12-05", ""))
	onceAuto := api.create(t, taskBody(t, "Once, auto", "scheduledDay", "2026-12-05", map[string]any{"miss_policy": "auto_discard"}))
	byAuto := api.create(t, taskBody(t, "By, auto", "deadline", "2026-12-05", map[string]any{"miss_policy": "auto_discard"}))
	whenever := api.create(t, taskBody(t, "Whenever, auto", "noDate", "", map[string]any{"miss_policy": "auto_discard"}))
	onceStays := api.create(t, taskBody(t, "Once, stays", "scheduledDay", "2026-12-05", nil))

	// A year and a half later: 2028-06-01 in Paris.
	s.clock.set(time.Date(2028, 6, 1, 10, 0, 0, 0, time.UTC))
	s.rollForward(t)
	const windowStart = "2027-06-01" // 366 days before 2028-06-01

	for _, task := range []taskView{cal, afterAuto} {
		rows := s.occurrenceRows(t, task.ID)
		assert.Equal(t, "2028-06-01", openRow(rows).Due, task.Title)
		assert.Equal(t, 1+366, countState(rows, "expired"), "%s: the one that was open, then a year of missed ones", task.Title)
		assert.Equal(t, "2026-12-05", rows[0].Due)
		for _, r := range rows[1:] {
			assert.GreaterOrEqual(t, r.Due, windowStart, "%s: nothing older than 366 days is recorded", task.Title)
		}
	}
	rows := s.occurrenceRows(t, calStays.ID)
	assert.Equal(t, "2028-06-01", openRow(rows).Due, "the latest date of the rule takes the place")
	assert.Zero(t, countState(rows, "expired"), "stays until handled: nothing expires")
	for _, r := range rows[1:] {
		if r.State == "superseded" {
			assert.GreaterOrEqual(t, r.Due, windowStart)
		}
	}
	assert.LessOrEqual(t, countState(rows, "superseded"), 1+366)
	for _, task := range []taskView{afterStays, onceStays} {
		rows := s.occurrenceRows(t, task.ID)
		require.Len(t, rows, 1, task.Title)
		assert.Equal(t, occRow{ID: rows[0].ID, State: "open", Due: "2026-12-05"}, rows[0], "%s stays however long ago", task.Title)
	}
	for _, task := range []taskView{onceAuto, byAuto} {
		rows := s.occurrenceRows(t, task.ID)
		require.Len(t, rows, 1, task.Title)
		assert.Equal(t, occRow{ID: rows[0].ID, State: "expired", Due: "2026-12-05", ActedOn: "2026-12-05"}, rows[0], "%s expires and nothing follows", task.Title)
	}
	assert.Equal(t, "open", s.occurrenceRows(t, whenever.ID)[0].State, "a one-off with no date never expires")

	// One step: running it again changes nothing.
	before := s.rows(t, "occurrences")
	s.rollForward(t)
	assert.Equal(t, before, s.rows(t, "occurrences"))

	// What Now shows: no trace of any of it, and no state.
	api = s.signIn(t, "ada@example.com")
	rec := api.do(t, http.MethodGet, "/api/v1/now", "")
	require.Equal(t, http.StatusOK, rec.Code)
	for _, word := range []string{"expired", "superseded", "discarded", "missed", "state"} {
		assert.NotContains(t, rec.Body.String(), word)
	}
	now := api.now(t)
	assert.ElementsMatch(t, []string{"Calendar, auto", "Calendar, stays", "After, auto"}, titles(now.DueToday))
	assert.ElementsMatch(t, []string{"After, stays", "Once, stays"}, titles(now.StillOpen))
	assert.Equal(t, []string{"Whenever, auto"}, titles(now.AnyTime))
}

// A calendar task that stays until handled is replaced, silently, when its
// next date arrives; past its end date the last one stays.
func TestACalendarTaskThatStaysIsReplacedByItsNextDate(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")} // Saturday 2026-12-05 in Paris
	task := api.create(t, calendarBody(t, "Bins", "2026-12-01",
		map[string]any{"pattern": "weekdays", "every": 1, "weekdays": []string{"monday"}}, "stays_until_handled", "2026-12-21"))
	assert.Equal(t, "2026-12-07", openRow(s.occurrenceRows(t, task.ID)).Due)

	s.clock.set(time.Date(2026, 12, 13, 22, 59, 59, 0, time.UTC)) // Sunday 23:59:59 in Paris
	s.rollForward(t)
	assert.Equal(t, "2026-12-07", openRow(s.occurrenceRows(t, task.ID)).Due, "it stays while its next date has not come")
	s.clock.set(time.Date(2026, 12, 13, 23, 0, 0, 0, time.UTC)) // Monday 14th, midnight
	s.rollForward(t)
	rows := s.occurrenceRows(t, task.ID)
	require.Len(t, rows, 2)
	assert.Equal(t, occRow{ID: rows[0].ID, State: "superseded", Due: "2026-12-07", ActedOn: "2026-12-14"}, rows[0], "replaced by nobody on the date of the next one")
	assert.Equal(t, "2026-12-14", openRow(rows).Due)
	now := api.now(t)
	require.Len(t, now.DueToday, 1, "the task appears once")

	s.clock.set(time.Date(2026, 12, 22, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	assert.Equal(t, "2026-12-21", openRow(s.occurrenceRows(t, task.ID)).Due)
	s.clock.set(time.Date(2027, 2, 1, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	rows = s.occurrenceRows(t, task.ID)
	assert.Equal(t, "2026-12-21", openRow(rows).Due, "past its end date the last one stays until handled")
	assert.Len(t, rows, 3)
	assert.Equal(t, []string{"Bins"}, titles(s.signIn(t, "ada@example.com").now(t).StillOpen))
}

// A task that repeats after completion and auto-discards counts each next
// date from the missed one, again and again.
func TestAfterCompletionWithAutoDiscardCountsFromTheMissedDate(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	task := api.create(t, withPolicy(t, repeatingBody(t, "Water the plants", 3, "days", "2026-12-05", ""), "auto_discard"))

	s.clock.set(time.Date(2026, 12, 6, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	assert.Equal(t, "2026-12-08", openRow(s.occurrenceRows(t, task.ID)).Due)
	s.clock.set(time.Date(2026, 12, 9, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	assert.Equal(t, "2026-12-11", openRow(s.occurrenceRows(t, task.ID)).Due)
	s.clock.set(time.Date(2026, 12, 20, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	rows := s.occurrenceRows(t, task.ID)
	var expired []string
	for _, r := range rows {
		if r.State == "expired" {
			expired = append(expired, r.Due)
			assert.Equal(t, r.Due, r.ActedOn)
		}
	}
	assert.Equal(t, []string{"2026-12-05", "2026-12-08", "2026-12-11", "2026-12-14", "2026-12-17"}, expired)
	assert.Equal(t, "2026-12-20", openRow(rows).Due)
}

// A one-off task that auto-discards disappears at the end of its day, with
// a scheduled day or a deadline, and nothing follows; one with no date never
// does. Nothing stale is shown even before the job runs: Now brings the
// household up to date itself, and acting on what expired is too late.
func TestAOneOffTaskThatAutoDiscardsExpiresAtTheEndOfItsDay(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	on := api.create(t, taskBody(t, "On the 6th", "scheduledDay", "2026-12-06", map[string]any{"miss_policy": "auto_discard"}))
	by := api.create(t, taskBody(t, "By the 6th", "deadline", "2026-12-06", map[string]any{"miss_policy": "auto_discard"}))
	api.create(t, taskBody(t, "Whenever", "noDate", "", map[string]any{"miss_policy": "auto_discard"}))

	s.clock.set(time.Date(2026, 12, 6, 22, 59, 59, 0, time.UTC)) // 23:59:59 on the 6th in Paris
	now := api.now(t)
	assert.ElementsMatch(t, []string{"On the 6th", "By the 6th"}, titles(now.DueToday))
	stale := now.DueToday[0].OccurrenceID

	s.clock.set(time.Date(2026, 12, 6, 23, 0, 0, 0, time.UTC)) // midnight
	// No job has run: acting on it is too late, and Now no longer shows it.
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(stale, "complete"), ""), http.StatusConflict, "occurrence_not_open")
	now = api.now(t)
	assert.Empty(t, now.DueToday)
	assert.Equal(t, []string{"Whenever"}, titles(now.AnyTime))
	for _, task := range []taskView{on, by} {
		rows := s.occurrenceRows(t, task.ID)
		require.Len(t, rows, 1)
		assert.Equal(t, occRow{ID: rows[0].ID, State: "expired", Due: "2026-12-06", ActedOn: "2026-12-06"}, rows[0])
	}
	s.rollForward(t)
	s.clock.set(time.Date(2027, 12, 6, 23, 0, 0, 0, time.UTC))
	s.rollForward(t)
	assert.Equal(t, []string{"Whenever"}, titles(s.signIn(t, "ada@example.com").now(t).AnyTime))
}

// Several instances running the job at once, and the job racing a
// completion, an undo and an edit: each change happens once, and the task
// ends with one open occurrence.
func TestTheJobRacingItselfAndMembers(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	var tasks []taskView
	for i := range 12 {
		tasks = append(tasks, api.create(t, calendarBody(t, fmt.Sprintf("Task %d", i), "2026-12-01", nil, "", "")))
	}
	// Four days later: each task has three missed days and today's.
	s.clock.set(time.Date(2026, 12, 9, 9, 0, 0, 0, time.UTC))
	var wg sync.WaitGroup
	for range 4 {
		wg.Go(func() { s.rollForward(t) })
	}
	wg.Wait()
	for _, task := range tasks {
		rows := s.occurrenceRows(t, task.ID)
		assert.Equal(t, 4, countState(rows, "expired"), "recorded once, however many ran")
		assert.Equal(t, "2026-12-09", openRow(rows).Due)
		assert.Len(t, rows, 5)
	}
	assert.Empty(t, s.logs.Find("bringing a household's tasks up to date failed"))

	// The job against a completion of a stale occurrence: whichever comes
	// first, the completion is too late and the day is recorded once.
	stale := openRow(s.occurrenceRows(t, tasks[0].ID)).ID
	s.clock.set(time.Date(2026, 12, 10, 9, 0, 0, 0, time.UTC))
	var code int
	wg.Go(func() { s.rollForward(t) })
	wg.Go(func() { code = api.do(t, http.MethodPost, occurrencePath(stale, "complete"), "").Code })
	wg.Wait()
	assert.Equal(t, http.StatusConflict, code)
	rows := s.occurrenceRows(t, tasks[0].ID)
	assert.Equal(t, 5, countState(rows, "expired"))
	assert.Equal(t, "2026-12-10", openRow(rows).Due)

	// The job against an edit of a stale task (its title, and its policy).
	s.clock.set(time.Date(2026, 12, 11, 9, 0, 0, 0, time.UTC))
	wg.Go(func() { s.rollForward(t) })
	wg.Go(func() {
		code = api.do(t, http.MethodPut, "/api/v1/tasks/"+tasks[1].ID, calendarBody(t, "Renamed", "2026-12-01", nil, "", "")).Code
	})
	wg.Wait()
	assert.Equal(t, http.StatusOK, code)
	rows = s.occurrenceRows(t, tasks[1].ID)
	assert.Equal(t, 6, countState(rows, "expired"))
	assert.Equal(t, "2026-12-11", openRow(rows).Due)
	assert.Equal(t, 1, countState(rows, "open"))

	// The job against an undo whose window straddles midnight.
	s.clock.set(time.Date(2026, 12, 11, 22, 59, 58, 0, time.UTC)) // 23:59:58 on the 11th in Paris
	occ := openRow(s.occurrenceRows(t, tasks[2].ID)).ID
	rec := api.do(t, http.MethodPost, occurrencePath(occ, "complete"), "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{"next_date":"2026-12-12"}`, rec.Body.String())
	s.clock.set(time.Date(2026, 12, 11, 23, 0, 2, 0, time.UTC)) // 00:00:02 on the 12th
	wg.Go(func() { s.rollForward(t) })
	wg.Go(func() { code = api.do(t, http.MethodPost, occurrencePath(occ, "undo"), "").Code })
	wg.Wait()
	assert.Equal(t, http.StatusNoContent, code)
	rows = s.occurrenceRows(t, tasks[2].ID)
	assert.Equal(t, 1, countState(rows, "open"))
	assert.Equal(t, "2026-12-12", openRow(rows).Due)
	assert.Zero(t, countState(rows, "done"), "the completion was undone")
	assert.Equal(t, occRow{ID: occ, State: "expired", Due: "2026-12-11", ActedOn: "2026-12-11"}, rows[slices.IndexFunc(rows, func(r occRow) bool { return r.ID == occ })],
		"brought back after its day had ended, it expired as it would have")
	assert.Empty(t, s.logs.Find("handler failed"), "no request failed")
}

// The ceiling of 1000 tasks with something to do stays right as the job
// changes tasks: a replaced occurrence still counts, an expired one-off
// frees its place.
func TestTheCeilingStaysRightThroughTheJob(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	_, err := s.admin.Exec(t.Context(), `WITH t AS (
			INSERT INTO tasks (id, household_id, title, schedule_kind, one_off_mode)
			SELECT gen_random_uuid(), $1, 'Task ' || n, 'one_off', 'no_date' FROM generate_series(1, 998) AS n
			RETURNING id, household_id)
		INSERT INTO occurrences (id, household_id, task_id, state) SELECT gen_random_uuid(), household_id, id, 'open' FROM t`, api.householdID(t))
	require.NoError(t, err)
	api.create(t, calendarBody(t, "Daily", "2026-12-01", nil, "", ""))
	api.create(t, taskBody(t, "Today only", "scheduledDay", "2026-12-05", map[string]any{"miss_policy": "auto_discard"}))
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "One more", "noDate", "", nil)), http.StatusConflict, "too_many_tasks")

	s.clock.set(time.Date(2026, 12, 6, 9, 0, 0, 0, time.UTC))
	s.rollForward(t)
	var open int
	require.NoError(t, s.admin.QueryRow(t.Context(), `SELECT count(*) FROM occurrences WHERE state = 'open'`).Scan(&open))
	assert.Equal(t, 999, open, "the calendar task still has one, the one-off has none")
	api.create(t, taskBody(t, "Its place", "noDate", "", nil))
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "One more", "noDate", "", nil)), http.StatusConflict, "too_many_tasks")
}

// A calendar task through the app: completing early answers the next date
// on its calendar, and an undo takes it back; switching to auto-discard
// expires at once an occurrence whose day has passed.
func TestCalendarTasksFromCreationToUndo(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")} // Saturday 2026-12-05
	weekly := map[string]any{"pattern": "weekdays", "every": 1, "weekdays": []string{"monday", "thursday"}}
	task := api.create(t, calendarBody(t, "Bins", "2026-12-01", weekly, "", ""))
	rec := api.do(t, http.MethodGet, "/api/v1/tasks/"+task.ID, "")
	require.Equal(t, http.StatusOK, rec.Code)
	assert.Contains(t, rec.Body.String(), `"miss_policy":"auto_discard"`, "a calendar task's default")
	assert.Contains(t, rec.Body.String(), `"weekdays":["monday","thursday"]`)

	occ := openRow(s.occurrenceRows(t, task.ID)).ID
	rec = api.do(t, http.MethodPost, occurrencePath(occ, "complete"), "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{"next_date":"2026-12-10"}`, rec.Body.String(), "done early, the next one stays on its calendar date")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodPost, occurrencePath(occ, "undo"), "").Code)
	assert.Equal(t, occRow{ID: occ, State: "open", Due: "2026-12-07"}, openRow(s.occurrenceRows(t, task.ID)))

	// Stays until handled, then left on the list past its day.
	rec = api.do(t, http.MethodPut, "/api/v1/tasks/"+task.ID, calendarBody(t, "Bins", "2026-12-01", weekly, "stays_until_handled", ""))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, occ, openRow(s.occurrenceRows(t, task.ID)).ID, "a policy change keeps the occurrence")
	s.clock.set(time.Date(2026, 12, 8, 9, 0, 0, 0, time.UTC)) // Tuesday
	assert.Equal(t, []string{"Bins"}, titles(api.now(t).StillOpen))
	// The preview of switching back shows what saving would give.
	rec = api.do(t, http.MethodPost, "/api/v1/schedule/preview?taskId="+task.ID+"&missPolicy=auto_discard",
		`{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"weekdays","every":1,"weekdays":["monday","thursday"]}}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"nextDates":["2026-12-10","2026-12-14","2026-12-17"]`)
	rec = api.do(t, http.MethodPost, "/api/v1/schedule/preview?taskId="+task.ID,
		`{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"weekdays","every":1,"weekdays":["monday","thursday"]}}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"nextDates":["2026-12-07","2026-12-10","2026-12-14"]`, "left out, the task's own policy")
	// Switching to auto-discard: it disappears at once.
	rec = api.do(t, http.MethodPut, "/api/v1/tasks/"+task.ID, calendarBody(t, "Bins", "2026-12-01", weekly, "auto_discard", ""))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	rows := s.occurrenceRows(t, task.ID)
	assert.Equal(t, "expired", rows[slices.IndexFunc(rows, func(r occRow) bool { return r.ID == occ })].State)
	assert.Equal(t, "2026-12-10", openRow(rows).Due)
	now := api.now(t)
	assert.Empty(t, now.StillOpen)
	assert.Empty(t, now.DueToday)
}
