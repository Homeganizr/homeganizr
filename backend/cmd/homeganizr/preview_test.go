package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// onceOnSaturday is a schedule whose sentence and note the catalogues have
// in every language, so each language's answer can be told apart.
const onceOnSaturday = `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"2026-12-12"}}`

func onceOnSaturdaySchedule(t *testing.T) schedule.Schedule {
	t.Helper()
	d, err := schedule.ParseDate("2026-12-12")
	require.NoError(t, err)
	return schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: d}}
}

// previewStack is the app with one household, created in English, whose
// member's session is cookie. Its clock reads Saturday 5 December 2026, in
// the household's time zone too.
type previewStack struct {
	appStack
	cookie *http.Cookie
}

func newPreviewStack(t *testing.T, cfg config.HTTPConfig) previewStack {
	t.Helper()
	s := newAppStack(t, appConfig(cfg))
	return previewStack{appStack: s, cookie: s.createHousehold(t, "ada@example.com", "en")}
}

// preview asks for a preview as the member, with an Accept-Language header.
func (s previewStack) preview(t *testing.T, acceptLanguage, body string) *httptest.ResponseRecorder {
	t.Helper()
	return s.call(t, http.MethodPost, "/api/v1/schedule/preview", body, "Accept-Language", acceptLanguage, "Cookie", cookieHeader(s.cookie))
}

// setLanguage saves the member's language.
func (s previewStack) setLanguage(t *testing.T, lang string) {
	t.Helper()
	rec := s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"`+lang+`"}`, "Cookie", cookieHeader(s.cookie))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
}

type previewAnswer struct {
	Sentence  string   `json:"sentence"`
	Note      *string  `json:"note"`
	NextDates []string `json:"nextDates"`
}

// The preview answers in the member's language: the request's language when
// the household was created, then the one they choose, whatever the
// Accept-Language header of the request.
func TestPreviewFollowsTheMembersLanguage(t *testing.T) {
	t.Parallel()
	sentences := map[string]string{}
	for _, tt := range []struct {
		name    string
		created string
		lang    language.Tag
	}{
		{"en", "en", i18n.English},
		{"fr", "fr", i18n.French},
		{"es", "es", i18n.Spanish},
	} {
		t.Run(tt.name, func(t *testing.T) {
			s := newAppStack(t, appConfig(testHTTPConfig()))
			ps := previewStack{appStack: s, cookie: s.createHousehold(t, "ada@example.com", tt.created)}
			rec := ps.preview(t, "ja", onceOnSaturday)
			require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
			var got previewAnswer
			require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
			want, err := schedule.Describe(onceOnSaturdaySchedule(t), tt.lang)
			require.NoError(t, err)
			assert.Equal(t, want, got.Sentence)
			assert.Nil(t, got.Note, "a one-off on a day has no note")
			assert.Equal(t, []string{"2026-12-12"}, got.NextDates)
			sentences[tt.lang.String()] = got.Sentence
		})
	}
	assert.Len(t, sentences, 3, "three languages")
	assert.NotEqual(t, sentences["en"], sentences["fr"], "French is not English")
	assert.NotEqual(t, sentences["en"], sentences["es"], "Spanish is not English")
	assert.NotEqual(t, sentences["fr"], sentences["es"])

	// The language the member chooses wins from then on.
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ps := previewStack{appStack: s, cookie: s.createHousehold(t, "ada@example.com", "en")}
	ps.setLanguage(t, "fr")
	rec := ps.preview(t, "en", onceOnSaturday)
	require.Equal(t, http.StatusOK, rec.Code)
	assert.Contains(t, rec.Body.String(), sentences["fr"])
}

func TestPreviewPatterns(t *testing.T) {
	t.Parallel()
	s := newPreviewStack(t, testHTTPConfig())
	tests := []struct {
		body, sentence, note string
		dates                []string
	}{
		{`{"kind":"oneOff","when":{"mode":"noDate"}}`, "Once, whenever it gets done.", "No date. It waits on the list.", []string{}},
		{`{"kind":"oneOff","when":{"mode":"deadline","date":"2027-03-14"}}`, "Once, by Sunday 14 March 2027.", "", []string{"2027-03-14"}},
		{`{"kind":"afterCompletion","every":1,"unit":"months","firstDue":"2026-12-07"}`, "Every month, counted from the day it was last done.",
			"First due Monday 7 December 2026. Done early or late, the next one moves with it.", []string{"2026-12-07", "2027-01-07", "2027-02-07"}},
		{`{"kind":"calendar","from":"2026-03-01","rule":{"pattern":"interval","every":2,"unit":"weeks"}}`, "Every 2 weeks, counted from Sunday 1 March 2026.",
			"Fixed to the calendar: doing it early or late never moves the next one.", []string{"2026-12-06", "2026-12-20", "2027-01-03"}},
		{`{"kind":"calendar","from":"2026-11-30","rule":{"pattern":"weekdays","every":1,"weekdays":["thursday","monday"]}}`, "Monday and Thursday, every week.",
			"Counted from Monday 30 November 2026. Fixed to the calendar: doing it early or late never moves the next one.", []string{"2026-12-07", "2026-12-10", "2026-12-14"}},
		{`{"kind":"calendar","from":"2026-12-01","end":"2027-01-31","rule":{"pattern":"dayOfMonth","every":1,"day":31}}`,
			"The 31st of the month, every month. In shorter months, the last day. Until Sunday 31 January 2027.",
			"Counted from Tuesday 1 December 2026. Fixed to the calendar: doing it early or late never moves the next one.", []string{"2026-12-31", "2027-01-31"}},
		{`{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"nthWeekday","every":3,"ordinal":"last","weekday":"friday"}}`,
			"The last Friday of the month, every 3 months.",
			"Counted from Tuesday 1 December 2026. Fixed to the calendar: doing it early or late never moves the next one.", []string{"2026-12-25", "2027-03-26", "2027-06-25"}},
	}
	for _, tt := range tests {
		t.Run(tt.sentence, func(t *testing.T) {
			rec := s.preview(t, "en", tt.body)
			require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
			var got previewAnswer
			require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
			assert.Equal(t, tt.sentence, got.Sentence)
			if tt.note == "" {
				assert.Nil(t, got.Note)
			} else if assert.NotNil(t, got.Note) {
				assert.Equal(t, tt.note, *got.Note)
			}
			assert.Equal(t, tt.dates, got.NextDates)
		})
	}
}

// A well-formed schedule the engine refuses answers 422 with a stable code
// and the reason in the request's language.
func TestPreviewInvalidSchedule(t *testing.T) {
	t.Parallel()
	s := newPreviewStack(t, testHTTPConfig())
	past, err := schedule.ParseDate("2026-12-04")
	require.NoError(t, err)
	refused := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: past}}
	_, err = schedule.Create(schedule.Task{Schedule: refused, Policy: schedule.StaysUntilHandled}, schedule.Date{Year: 2026, Month: 12, Day: 5})
	var ve *schedule.ValidationError
	require.ErrorAs(t, err, &ve)

	for _, lang := range []language.Tag{i18n.French, i18n.Spanish, i18n.English} {
		s.setLanguage(t, lang.String())
		rec := s.preview(t, "ja", `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"2026-12-04"}}`)
		assert.Equal(t, http.StatusUnprocessableEntity, rec.Code, lang)
		var got struct{ Code, Message string }
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
		assert.Equal(t, "invalid_schedule", got.Code)
		assert.Equal(t, ve.Message(lang), got.Message, lang)
	}

	rec := s.preview(t, "en", `{"kind":"calendar","from":"2026-12-01","end":"2026-11-01","rule":{"pattern":"interval","every":1,"unit":"days"}}`)
	assert.Equal(t, http.StatusUnprocessableEntity, rec.Code)
	assert.JSONEq(t, `{"code":"invalid_schedule","field":"calendar.end","message":"The end date must not be before Tuesday 1 December 2026."}`, rec.Body.String())

	// Each refusal is logged once, at Warn, with the engine's field and its
	// stable reason, in English whatever the answer's language, and never
	// the translated message.
	refusals := s.logs.Find("request refused")
	require.Len(t, refusals, 4)
	for _, line := range refusals {
		assert.Equal(t, "WARN", line.Level)
		assert.Equal(t, "invalid_schedule", line.Str(observability.KeyRule))
		assert.InDelta(t, 422, line.Attrs[observability.KeyStatus], 0)
	}
	assert.Equal(t, ve.Field, refusals[0].Str(observability.KeyField))
	assert.Equal(t, string(ve.Reason), refusals[0].Str(observability.KeyReason))
	assert.Equal(t, "calendar.end", refusals[3].Str(observability.KeyField))
	assert.Equal(t, string(schedule.EndBeforeStart), refusals[3].Str(observability.KeyReason))
	assert.NotContains(t, s.logs.Text(), ve.Message(i18n.French))
}

// The contract refuses what does not fit its shape, before the engine.
func TestPreviewContractRefusals(t *testing.T) {
	t.Parallel()
	s := newPreviewStack(t, testHTTPConfig())
	for name, body := range map[string]string{
		"unknown kind":        `{"kind":"sometimes"}`,
		"no kind":             `{"when":{"mode":"noDate"}}`,
		"every 0":             `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"interval","every":0,"unit":"days"}}`,
		"every 1000":          `{"kind":"afterCompletion","every":1000,"unit":"days","firstDue":"2026-12-07"}`,
		"day 32":              `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"dayOfMonth","every":1,"day":32}}`,
		"no weekday":          `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"weekdays","every":1,"weekdays":[]}}`,
		"weekday twice":       `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"weekdays","every":1,"weekdays":["monday","monday"]}}`,
		"fifth weekday":       `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"nthWeekday","every":1,"ordinal":"fifth","weekday":"monday"}}`,
		"date on no date":     `{"kind":"oneOff","when":{"mode":"noDate","date":"2026-12-12"}}`,
		"no date":             `{"kind":"oneOff","when":{"mode":"scheduledDay"}}`,
		"30 February":         `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"2027-02-30"}}`,
		"not a date":          `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"next week"}}`,
		"unit on weekdays":    `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"weekdays","every":1,"unit":"days","weekdays":["monday"]}}`,
		"rule on after done":  `{"kind":"afterCompletion","every":1,"unit":"days","firstDue":"2026-12-07","rule":{"pattern":"interval"}}`,
		"wrong case property": `{"kind":"afterCompletion","every":1,"unit":"days","FirstDue":"2026-12-07"}`,
	} {
		rec := s.preview(t, "fr", body)
		assert.Equal(t, http.StatusBadRequest, rec.Code, "%s: %s", name, rec.Body.String())
		assert.Contains(t, rec.Body.String(), `"code":"invalid_request"`, name)
	}
}

// An integer written with a zero fraction fits the contract, so it is
// answered like the plain integer, not refused as a schedule of unknown kind.
func TestPreviewAcceptsWholeNumbersWithAFraction(t *testing.T) {
	t.Parallel()
	s := newPreviewStack(t, testHTTPConfig())
	for _, tt := range []struct{ plain, fractional string }{
		{`{"kind":"afterCompletion","every":1,"unit":"days","firstDue":"2026-12-05"}`, `{"kind":"afterCompletion","every":1.0,"unit":"days","firstDue":"2026-12-05"}`},
		{`{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"dayOfMonth","every":1,"day":31}}`, `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"dayOfMonth","every":1.0,"day":31.0}}`},
	} {
		want := s.preview(t, "en", tt.plain)
		require.Equal(t, http.StatusOK, want.Code, want.Body.String())
		got := s.preview(t, "en", tt.fractional)
		assert.Equal(t, http.StatusOK, got.Code, got.Body.String())
		assert.JSONEq(t, want.Body.String(), got.Body.String())
	}
}

// languageTransport sends every request with an Accept-Language header.
type languageTransport struct{ lang string }

func (l languageTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	r.Header.Set("Accept-Language", l.lang)
	return http.DefaultTransport.RoundTrip(r)
}

// Over MCP nobody is signed in until access tokens exist: the tool answers
// not_signed_in, in the language of the /mcp request's Accept-Language
// header, and the preview is not made.
func TestPreviewOverMCPNeedsSignIn(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	s := newAppStack(t, appConfig(cfg))
	s.createHousehold(t, "ada@example.com", "en")
	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)

	var args map[string]any
	require.NoError(t, json.Unmarshal([]byte(`{"body":`+onceOnSaturday+`}`), &args))
	for header, lang := range map[string]language.Tag{"fr": i18n.French, "es": i18n.Spanish, "en": i18n.English, "de": i18n.English} {
		t.Run(header, func(t *testing.T) {
			client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
			session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{
				Endpoint:   ts.URL + "/mcp",
				HTTPClient: &http.Client{Transport: languageTransport{lang: header}},
			}, nil)
			require.NoError(t, err)
			t.Cleanup(func() { _ = session.Close() })

			for name, arguments := range map[string]map[string]any{"preview_schedule": args, "get_me": {}} {
				call, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: name, Arguments: arguments})
				require.NoError(t, err)
				assert.True(t, call.IsError, name)
				require.NotEmpty(t, call.Content)
				text, ok := call.Content[0].(*sdk.TextContent)
				require.True(t, ok)
				assert.Contains(t, text.Text, `"not_signed_in"`, name)
				msg, err := json.Marshal(i18n.Render(lang, i18n.ErrorNotSignedIn, nil))
				require.NoError(t, err)
				assert.Contains(t, text.Text, string(msg), name)
			}
		})
	}
	assert.Empty(t, s.logs.Find("schedule previewed"), "no preview was made")
}

// The tool is published with the contract's schedule as its input.
func TestPreviewToolIsListed(t *testing.T) {
	t.Parallel()
	cfg := testHTTPConfig()
	cfg.MaxBodyBytes = 64 << 10
	s := newStack(t, cfg)
	ts := httptest.NewServer(s.public)
	t.Cleanup(ts.Close)
	client := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil)
	session, err := client.Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL + "/mcp"}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })
	tools, err := session.ListTools(t.Context(), nil)
	require.NoError(t, err)
	var found *sdk.Tool
	for _, tool := range tools.Tools {
		if tool.Name == "preview_schedule" {
			found = tool
		}
	}
	require.NotNil(t, found)
	assert.True(t, strings.HasPrefix(found.Description, "Preview a schedule"))
	schema, err := json.Marshal(found.InputSchema)
	require.NoError(t, err)
	assert.Contains(t, string(schema), `"$defs"`)
	assert.Contains(t, string(schema), `"CalendarRule"`)
}

// A member who previews too fast is told to wait.
func TestPreviewIsLimitedPerMember(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Preview = config.PreviewConfig{RatePerMinute: 60, Burst: 2}
	s := newInviteAppStack(t, cfg)
	ps := previewStack{appStack: s, cookie: s.createHousehold(t, "ada@example.com", "en")}
	bea, _ := s.inviteMember(t, membersAPI{s, ps.cookie}, "Bea", "bea@example.com")
	s.clock.set(time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)) // before the Saturday
	for range 2 {
		require.Equal(t, http.StatusOK, ps.preview(t, "en", onceOnSaturday).Code)
	}
	rec := ps.preview(t, "en", onceOnSaturday)
	assert.Equal(t, http.StatusTooManyRequests, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"code":"too_many_requests"`)
	assert.Equal(t, "1", rec.Header().Get("Retry-After"))

	other := previewStack{appStack: s, cookie: bea}
	assert.Equal(t, http.StatusOK, other.preview(t, "en", onceOnSaturday).Code)
}
