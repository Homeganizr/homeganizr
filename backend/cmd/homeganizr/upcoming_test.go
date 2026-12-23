package main

import (
	"encoding/json"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type upcomingView struct {
	Today string `json:"today"`
	From  string `json:"from"`
	To    string `json:"to"`
	Tasks []struct {
		ID        string  `json:"id"`
		Title     string  `json:"title"`
		TimeOfDay *string `json:"time_of_day"`
	} `json:"tasks"`
	Days []struct {
		Date    string `json:"date"`
		Entries []struct {
			OccurrenceID string `json:"occurrence_id"`
			Actionable   bool   `json:"actionable"`
			Deadline     bool   `json:"deadline"`
			TaskID       string `json:"task_id"`
		} `json:"entries"`
	} `json:"days"`
}

func (a tasksAPI) upcoming(t *testing.T) upcomingView {
	t.Helper()
	rec := a.do(t, http.MethodGet, "/api/v1/upcoming", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var u upcomingView
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &u), rec.Body.String())
	return u
}

// title is the title of the task an entry refers to.
func (u upcomingView) title(taskID string) string {
	for _, task := range u.Tasks {
		if task.ID == taskID {
			return task.Title
		}
	}
	return ""
}

// rows are the titles by date, a row that cannot be acted on marked "~".
func (u upcomingView) rows() map[string][]string {
	out := map[string][]string{}
	for _, d := range u.Days {
		for _, e := range d.Entries {
			title := u.title(e.TaskID)
			if !e.Actionable {
				title = "~" + title
			}
			out[d.Date] = append(out[d.Date], title)
		}
	}
	return out
}

func thursdayBody(t *testing.T, title string, extra map[string]any) string {
	t.Helper()
	sch := map[string]any{"kind": "calendar", "from": "2026-12-01", "rule": map[string]any{"pattern": "weekdays", "every": 1, "weekdays": []string{"thursday"}}}
	for k, v := range extra {
		sch[k] = v
	}
	b, err := json.Marshal(map[string]any{"title": title, "schedule": sch})
	require.NoError(t, err)
	return string(b)
}

// Upcoming through the app as serve wires it (Europe/Paris; the clock is
// 2026-12-05 09:00 UTC, so today is Saturday 5 December and the window is 6
// December to 9 January), against a real database.
func TestUpcomingFromCreationToActingEarly(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}

	assert.Empty(t, api.upcoming(t).Days, "nothing yet")
	api.create(t, taskBody(t, "today", "scheduledDay", "2026-12-05", nil))
	api.create(t, taskBody(t, "whenever", "noDate", "", nil))
	api.create(t, taskBody(t, "tomorrow", "scheduledDay", "2026-12-06", nil))
	api.create(t, taskBody(t, "last day", "scheduledDay", "2027-01-09", nil))
	api.create(t, taskBody(t, "too far", "scheduledDay", "2027-01-10", nil))
	api.create(t, taskBody(t, "form", "deadline", "2026-12-08", map[string]any{"time_of_day": "08:30"}))
	api.create(t, taskBody(t, "form today", "deadline", "2026-12-05", nil))
	api.create(t, repeatingBody(t, "filter", 1, "weeks", "2026-12-12", ""))
	cal := api.create(t, thursdayBody(t, "bins", map[string]any{"end": "2026-12-24"}))

	up := api.upcoming(t)
	assert.Equal(t, "2026-12-05", up.Today)
	assert.Equal(t, "2026-12-06", up.From)
	assert.Equal(t, "2027-01-09", up.To)
	assert.Equal(t, map[string][]string{
		"2026-12-06": {"tomorrow"},
		"2026-12-08": {"form"},
		"2026-12-10": {"bins"},
		"2026-12-12": {"filter"},
		"2026-12-17": {"~bins"},
		"2026-12-24": {"~bins"},
		"2027-01-09": {"last day"},
	}, up.rows(), "the end date is inclusive, today and the 36th day are out")
	for i := 1; i < len(up.Days); i++ {
		assert.Less(t, up.Days[i-1].Date, up.Days[i].Date)
	}
	form := up.Days[1].Entries[0]
	assert.True(t, form.Deadline)
	assert.Equal(t, "form", up.title(form.TaskID))
	for _, task := range up.Tasks {
		if task.ID == form.TaskID {
			require.NotNil(t, task.TimeOfDay)
			assert.Equal(t, "08:30", *task.TimeOfDay)
		}
	}
	assert.Len(t, up.Tasks, 5, "each task once, however many dates it is on: tomorrow, last day, form, filter, bins")
	assert.NotEmpty(t, form.OccurrenceID)
	assert.NotContains(t, api.do(t, http.MethodGet, "/api/v1/upcoming", "").Body.String(), `"~`)

	// A projection carries no occurrence.
	projection := up.Days[4].Entries[0]
	assert.Empty(t, projection.OccurrenceID)
	assert.False(t, projection.Actionable)

	// Completing the nearest occurrence early with the ordinary operation:
	// the following date stays where it was, and can now be acted on.
	bins := up.Days[2].Entries[0]
	require.True(t, bins.Actionable)
	assert.Equal(t, cal.ID, bins.TaskID)
	rec := api.do(t, http.MethodPost, occurrencePath(bins.OccurrenceID, "complete"), "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{"next_date":"2026-12-17"}`, rec.Body.String())
	up = api.upcoming(t)
	assert.Equal(t, []string{"bins"}, up.rows()["2026-12-17"])
	assert.NotContains(t, up.rows(), "2026-12-10")
	assert.Equal(t, s.openOccurrence(t, cal.ID), up.Days[3].Entries[0].OccurrenceID)

	rec = api.do(t, http.MethodPost, occurrencePath(bins.OccurrenceID, "undo"), "")
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	up = api.upcoming(t)
	assert.Equal(t, []string{"bins"}, up.rows()["2026-12-10"])
	assert.Equal(t, []string{"~bins"}, up.rows()["2026-12-17"])

	// A repeats-after-completion task discarded early: one interval after
	// today.
	filter := up.Days[3].Entries[0]
	rec = api.do(t, http.MethodPost, occurrencePath(filter.OccurrenceID, "discard"), "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{"next_date":"2026-12-12"}`, rec.Body.String())
	assert.Equal(t, []string{"filter"}, api.upcoming(t).rows()["2026-12-12"])

	// A one-off completed early leaves.
	tomorrow := api.upcoming(t).Days[0].Entries[0]
	require.Equal(t, "tomorrow", api.upcoming(t).title(tomorrow.TaskID))
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPost, occurrencePath(tomorrow.OccurrenceID, "complete"), "").Code)
	assert.NotContains(t, api.upcoming(t).rows(), "2026-12-06")
}

// A calendar task whose open occurrence is on Now has projections only.
func TestUpcomingOfACalendarTaskOnNow(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	sat, err := json.Marshal(map[string]any{"title": "Water", "schedule": map[string]any{
		"kind": "calendar", "from": "2026-12-05", "rule": map[string]any{"pattern": "weekdays", "every": 1, "weekdays": []string{"saturday"}},
	}})
	require.NoError(t, err)
	api.create(t, string(sat))
	require.Len(t, api.now(t).DueToday, 1)

	up := api.upcoming(t)
	assert.Equal(t, []string{"~Water"}, up.rows()["2026-12-12"])
	assert.Len(t, up.rows(), 5, "12, 19, 26 December, 2 and 9 January")
	for _, d := range up.Days {
		assert.Empty(t, d.Entries[0].OccurrenceID)
	}
}

func TestUpcomingStaysInTheHousehold(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := tasksAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	ada.create(t, taskBody(t, "Ada's", "scheduledDay", "2026-12-08", nil))
	ada.create(t, thursdayBody(t, "Ada's weekly", nil))
	assert.Empty(t, bea.upcoming(t).Days, "another household's tasks never appear")
	assert.NotEmpty(t, ada.upcoming(t).Days)
	bea.create(t, taskBody(t, "Bea's", "scheduledDay", "2026-12-09", nil))
	assert.Equal(t, map[string][]string{"2026-12-09": {"Bea's"}}, bea.upcoming(t).rows())

	requireRefusal(t, s.call(t, http.MethodGet, "/api/v1/upcoming", ""), http.StatusUnauthorized, "not_signed_in")
}
