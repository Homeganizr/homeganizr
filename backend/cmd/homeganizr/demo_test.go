package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

const (
	demoOwner  = "owner@example.test"
	demoMember = "member@example.test"
)

func demoConfig(mode string) config.Config {
	cfg := liveConfig()
	cfg.HTTP.TrustedProxies = "192.0.2.1, 127.0.0.1, ::1" // X-Forwarded-For says who a visitor is
	cfg.Demo = config.DemoConfig{
		Mode: mode, ResetInterval: 24 * time.Hour, OwnerEmail: demoOwner, MemberEmail: demoMember, Password: testPassword,
	}
	return cfg
}

// visitors gives each visitor a network of their own.
var visitors atomic.Int32

func (s appStack) visitor(t *testing.T, email string) *browser {
	t.Helper()
	b := newBrowser()
	rec := s.signInAs(t, b, fmt.Sprintf("2001:db8:%x::1", visitors.Add(1)), email, testPassword)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	return b
}

func (s appStack) health(t *testing.T) gen.Health {
	t.Helper()
	rec := s.call(t, http.MethodGet, "/api/v1/health", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var h gen.Health
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &h))
	return h
}

func demoTaskTitles(t *testing.T, s appStack) []string {
	t.Helper()
	found, err := s.owner.Query(t.Context(), `SELECT title FROM tasks WHERE deleted_at IS NULL ORDER BY title`)
	require.NoError(t, err)
	defer found.Close()
	var titles []string
	for found.Next() {
		var title string
		require.NoError(t, found.Scan(&title))
		titles = append(titles, title)
	}
	require.NoError(t, found.Err())
	return titles
}

// publicDemo is the decision for every operation of the contract: whether a
// public demo refuses it. A new operation fails the test below until it is
// decided here and in the contract.
var publicDemo = map[string]bool{
	// Would lock the other visitors out, or change who belongs here.
	"changeMyPassword": true, "deleteMyAccount": true, "requestMyEmailChange": true, "confirmEmailChange": true,
	"requestPasswordReset": true, "resetPassword": true, "changeHouseholdOwner": true, "removeMember": true,
	"startMyTwoStep": true, "confirmMyTwoStep": true, "turnOffMyTwoStep": true, "replaceMyRecoveryCodes": true, "turnOffMemberTwoStep": true,
	"signOutOtherDevices": true, "removeDevice": true,
	// Would reach other people.
	"createInvite": true, "resendInvite": true, "withdrawInvite": true, "acceptInvite": true,
	// Changes the household for everybody, or gives access that outlives the visit.
	"updateHousehold": true, "updateAgentSettings": true, "createAgentToken": true,
	// Would publish a stranger's picture.
	"setPlacePicture": true, "setItemPicture": true,

	"getHealth": false, "getSetup": false, "setUpHousehold": false, "signIn": false, "completeSignIn": false, "getMyTwoStep": false, "signOut": false, "getMe": false, "updateMe": false, "updateMyProfile": false, "getMyEmailChange": false, "cancelMyEmailChange": false, "listDevices": false, "openLive": false,
	"listMembers": false, "listInvites": false, "getAgentSettings": false, "listAgentTokens": false, "revokeAgentToken": false, "listAgentConnections": false, "endAgentConnection": false,
	"listPlaces": false, "createPlace": false, "renamePlace": false, "movePlace": false, "deletePlace": false, "reorderPlaces": false, "removePlacePicture": false,
	"listItems": false, "createItem": false, "getItem": false, "updateItem": false, "moveItem": false, "deleteItem": false, "changeItemQuantity": false, "listExpiringItems": false, "listLowItems": false, "searchThings": false, "removeItemPicture": false, "getPicture": false,
	"getNow": false, "getUpcoming": false, "listTasks": false, "createTask": false, "getTask": false, "updateTask": false, "deleteTask": false, "pauseTask": false, "resumeTask": false, "previewSchedule": false,
	"completeOccurrence": false, "discardOccurrence": false, "undoOccurrence": false, "setStepTicked": false,
}

func TestEveryOperationIsDecidedForAPublicDemo(t *testing.T) {
	t.Parallel()
	normal, store, public := newAppStack(t, demoConfig("")), newAppStack(t, demoConfig(config.DemoStore)), newAppStack(t, demoConfig(config.DemoPublic))
	normalMember := normal.newMember(t, "ada@example.com")
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	refusal := i18n.Render(i18n.English, i18n.ErrorNotInPublicDemo, nil)
	params := regexp.MustCompile(`\{\w+\}`)
	refuses := func(s appStack, b *browser, method, target, body, contentType string) bool {
		rec := s.call(t, method, "/api/v1"+target, body, "Cookie", b.header(), "Content-Type", contentType)
		if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), "not_in_public_demo") {
			return false
		}
		var e gen.Error
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &e))
		assert.Equal(t, refusal, e.Message)
		return true
	}
	seen := map[string]bool{}
	for path, item := range spec.Paths.Map() {
		for method, op := range item.Operations() {
			id := strings.ToLower(op.OperationID[:1]) + op.OperationID[1:]
			seen[id] = true
			want, decided := publicDemo[id]
			assert.True(t, decided, "%s is not decided", id)
			target := strings.TrimPrefix(params.ReplaceAllString(path, uuid.NewString()), "/api/v1")
			body, contentType := "", "application/json"
			if op.RequestBody != nil {
				// Nothing valid: the answer does not wait for the rest of the request.
				if body = "{}"; op.RequestBody.Value.Content.Get("application/octet-stream") != nil {
					body, contentType = "", "application/octet-stream"
				}
			}
			// A new session each time: some operations end it.
			assert.Equal(t, want, refuses(public, public.visitor(t, demoOwner), method, target, body, contentType), id)
			if want {
				assert.False(t, refuses(store, store.visitor(t, demoOwner), method, target, body, contentType), "%s on a store demo", id)
				assert.False(t, refuses(normal, normalMember.copyOf(), method, target, body, contentType), "%s on a normal server", id)
			}
		}
	}
	for id := range publicDemo {
		assert.True(t, seen[id], "%s is not an operation any more", id)
	}
	for _, title := range demoTaskTitles(t, public) {
		assert.NotEmpty(t, title)
	}
}

// The refusal does not tell a stranger anything a signed-out answer would not.
func TestAPublicDemoStillAsksToSignIn(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoPublic))
	requireRefusal(t, s.call(t, http.MethodPut, "/api/v1/me/password", "{}"), http.StatusUnauthorized, "not_signed_in")
	fr := s.call(t, http.MethodPost, "/api/v1/me/deletion", "{}", "Cookie", s.visitor(t, demoOwner).header(), "Accept-Language", "fr")
	requireRefusal(t, fr, http.StatusForbidden, "not_in_public_demo")
}

func TestAnAgentIsRefusedWhatAPublicDemoRefuses(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoStore))
	owner := s.visitor(t, demoOwner)
	secret := agentsAPI{s, owner.session()}.create(t, `{"name":"Bot","access":"read_write"}`).Secret
	ts := httptest.NewServer(s.asPublicDemo())
	t.Cleanup(ts.Close)
	bot := agent(t, ts.URL, secret)

	failed, health := useTool(t, bot, "get_health", nil)
	require.False(t, failed, health)
	assert.Contains(t, health, `"kind":"store"`)
	assert.Contains(t, health, `"resets_at"`)

	// The tools the contract offers to agents among what is refused.
	for tool, args := range map[string]map[string]any{
		"set_place_picture": {"placeId": uuid.NewString(), "body": "aGVsbG8="},
		"set_item_picture":  {"itemId": uuid.NewString(), "body": "aGVsbG8="},
	} {
		failed, text := useTool(t, bot, tool, args)
		assert.True(t, failed)
		assert.Contains(t, text, "not_in_public_demo", tool)
		assert.Contains(t, text, i18n.Render(i18n.English, i18n.ErrorNotInPublicDemo, nil), tool)
	}
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	refused := 0
	for _, item := range spec.Paths.Map() {
		for _, op := range item.Operations() {
			if op.Extensions["x-public-demo"] == "refused" && op.Extensions["x-mcp"] != false {
				refused++
			}
		}
	}
	assert.Equal(t, 2, refused, "every other refused operation is no tool at all")
}

func TestHealthTellsWhatKindOfDemoItIs(t *testing.T) {
	t.Parallel()
	normal := newAppStack(t, demoConfig(""))
	rec := normal.call(t, http.MethodGet, "/api/v1/health", "")
	require.Equal(t, http.StatusOK, rec.Code)
	assert.NotContains(t, rec.Body.String(), "demo")
	assert.Nil(t, normal.demo)

	store := newAppStack(t, demoConfig(config.DemoStore))
	h := store.health(t)
	require.NotNil(t, h.Demo)
	assert.Equal(t, gen.Demo{Kind: gen.DemoStore, ResetsAt: store.clock.Now().Add(24 * time.Hour)}, *h.Demo, "its sign-in is shown to nobody")

	public := newAppStack(t, demoConfig(config.DemoPublic))
	h = public.health(t)
	require.NotNil(t, h.Demo)
	assert.Equal(t, gen.DemoPublic, h.Demo.Kind)
	assert.Equal(t, &gen.DemoSignIn{Email: demoOwner, Password: testPassword}, h.Demo.SignIn)
	for _, s := range []appStack{store, public} {
		assert.NotContains(t, s.logs.Text(), testPassword)
		assert.NotContains(t, s.logs.Text(), "example.test\"")
	}
}

// Everything works on a store demo, and the reset brings back what was there.
func TestAResetBringsTheDemoBack(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, demoConfig(config.DemoStore))
	seeded := demoTaskTitles(t, s.appStack)
	require.NotEmpty(t, seeded)
	assert.Equal(t, 3, s.rows(t, "members"))

	owner, member := s.visitor(t, demoOwner), s.visitor(t, demoMember)
	taken := member.copyOf()
	require.Equal(t, http.StatusNoContent, s.deleteAccount(t, member, testPassword).Code)
	tasksAPI{s.appStack, owner.session()}.create(t, taskBody(t, "Written by a visitor", "noDate", "", nil))
	live := s.open(t, owner.session())

	next, err := s.demo.ResetIfDue(t.Context())
	require.NoError(t, err)
	assert.Equal(t, s.clock.Now().Add(24*time.Hour), next)
	assert.True(t, s.signedIn(t, owner), "not due yet")

	s.clock.Advance(24*time.Hour + time.Minute)
	_, err = s.demo.ResetIfDue(t.Context())
	require.NoError(t, err)
	assert.Equal(t, "session.ended", live.next(t).typ)
	assert.False(t, s.signedIn(t, owner))
	assert.False(t, s.signedIn(t, taken))
	assert.Zero(t, s.rows(t, "sessions"))
	assert.Zero(t, s.rows(t, "devices"))
	assert.Equal(t, seeded, demoTaskTitles(t, s.appStack))
	assert.Equal(t, 3, s.rows(t, "members"))
	assert.Equal(t, s.clock.Now().Add(24*time.Hour), s.health(t).Demo.ResetsAt)
	s.visitor(t, demoOwner)
	s.visitor(t, demoMember)
}

// What a visitor sees on the screens, through the app's own answers.
func TestTheDemoCanBeUsed(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoPublic))
	b := s.visitor(t, demoOwner)
	for _, path := range []string{"/api/v1/now", "/api/v1/tasks", "/api/v1/places", "/api/v1/members", "/api/v1/me"} {
		rec := s.asBrowser(t, b, http.MethodGet, path, "")
		require.Equal(t, http.StatusOK, rec.Code, "%s: %s", path, rec.Body.String())
	}
	due, moved, err := s.rollForwarder.Tasks.RollForwardDue(t.Context())
	require.NoError(t, err)
	assert.True(t, due)
	assert.Zero(t, moved, "the seed is up to date as it is")
	tasksAPI{s, b.session()}.create(t, taskBody(t, "Written by a visitor", "noDate", "", nil))
}

func TestServersThatShareADemoResetItOnce(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoStore))
	s.clock.Advance(25 * time.Hour)
	ctx := observability.WithLogger(t.Context(), s.logger)
	resets := len(s.logs.Find("the demo is as it began"))
	var all sync.WaitGroup
	errs := make([]error, 4)
	for i := range errs {
		all.Go(func() { _, errs[i] = s.demo.ResetIfDue(ctx) })
	}
	all.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}
	assert.Len(t, s.logs.Find("the demo is as it began"), resets+1)
}

// Requests go on while the demo is reset again and again: each is answered as
// before the reset or as after it, never with a failure of the server.
func TestAResetWhileRequestsAreInFlight(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoStore))
	var stop atomic.Bool
	var all sync.WaitGroup
	codes := make(chan int, 10000)
	for range 3 {
		all.Go(func() {
			for !stop.Load() {
				b := newBrowser()
				rec := s.signInAs(t, b, home, demoOwner, testPassword)
				codes <- rec.Code
				if rec.Code != http.StatusOK {
					continue
				}
				codes <- s.call(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Now", "noDate", "", nil), "Cookie", b.header()).Code
				codes <- s.call(t, http.MethodGet, "/api/v1/now", "", "Cookie", b.header()).Code
			}
		})
	}
	for range 5 {
		s.clock.Advance(25 * time.Hour)
		_, err := s.demo.ResetIfDue(t.Context())
		if err != nil {
			require.ErrorIs(t, err, store.ErrDemoBusy)
		}
	}
	stop.Store(true)
	all.Wait()
	close(codes)
	for code := range codes {
		assert.Contains(t, []int{http.StatusOK, http.StatusCreated, http.StatusUnauthorized, http.StatusTooManyRequests}, code)
	}
	for _, line := range s.logs.AtLevel("ERROR") {
		t.Error(line.Message, line.Attrs)
	}
	assert.Equal(t, 1, s.rows(t, "household"))
}

// Many visitors share the one account: none is signed out by the next, and
// none sees the others' devices.
func TestVisitorsOfAPublicDemoShareAnAccount(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoPublic))
	first := s.visitor(t, demoOwner)
	for range service.MaxDevices + 2 {
		s.visitor(t, demoOwner)
	}
	require.True(t, s.signedIn(t, first))
	rec := s.asBrowser(t, first, http.MethodGet, "/api/v1/devices", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, 1, strings.Count(rec.Body.String(), `"last_used_at"`), rec.Body.String())
}

// One visitor cannot use up what the others share: the devices of the account,
// its live connections and its writes. A normal server counts per member only.
func TestOneClientCannotUseUpAPublicDemo(t *testing.T) {
	t.Parallel()
	const other = "203.0.113.77"
	cfg := demoConfig(config.DemoPublic)
	cfg.Tasks.WriteRatePerMinute, cfg.Tasks.WriteBurst = 1, 2
	s := newLiveStack(t, cfg)

	var b *browser
	for range service.SharedSignIns {
		b = newBrowser()
		require.Equal(t, http.StatusOK, s.signInAs(t, b, home, demoOwner, testPassword).Code)
	}
	full := s.signInAs(t, newBrowser(), home, demoMember, testPassword)
	requireRefusal(t, full, http.StatusTooManyRequests, "too_many_attempts")
	assert.NotEmpty(t, full.Header().Get("Retry-After"))
	require.Equal(t, http.StatusOK, s.signInAs(t, b, home, demoOwner, testPassword).Code, "a known device takes no new place")
	require.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), other, demoOwner, testPassword).Code)
	s.clock.Advance(time.Hour)
	require.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, demoOwner, testPassword).Code)

	write := func(addr string) int {
		return s.call(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Now", "noDate", "", nil), "Cookie", b.header(), "X-Forwarded-For", addr).Code
	}
	assert.Equal(t, http.StatusCreated, write(home))
	assert.Equal(t, http.StatusCreated, write(home))
	assert.Equal(t, http.StatusTooManyRequests, write(home))
	assert.Equal(t, http.StatusCreated, write(other))

	var first *liveClient
	for range demoConnectionsPerClient {
		if l := s.open(t, b.session(), "X-Forwarded-For", home); first == nil {
			first = l
		}
	}
	_, resp, err := s.dial(t, b.session(), "X-Forwarded-For", home)
	require.Error(t, err)
	require.Equal(t, http.StatusTooManyRequests, resp.StatusCode)
	s.open(t, b.session(), "X-Forwarded-For", other)
	require.NoError(t, first.ws.CloseNow())
	require.Eventually(t, func() bool {
		ws, _, err := s.dial(t, b.session(), "X-Forwarded-For", home)
		return ws != nil && err == nil
	}, 5*time.Second, 20*time.Millisecond, "a closed connection gives its place back")
}

func TestANormalServerHasNoLimitPerClient(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, demoConfig(config.DemoStore))
	for range service.SharedSignIns + 2 {
		require.Equal(t, http.StatusOK, s.signInAs(t, newBrowser(), home, demoOwner, testPassword).Code)
	}
}

func TestADemoSendsNoEmail(t *testing.T) {
	t.Parallel()
	sender, err := mailSender(demoConfig(config.DemoStore))
	require.NoError(t, err)
	ctx, rec := logtest.Context(t, t.Context())
	require.NoError(t, sender.Send(ctx, mail.Message{To: "kim@example.test", Subject: "Private", Text: "Private", Link: "https://example.test/secret"}))
	line := rec.One("email dropped: this server is a demo and sends none")
	assert.Empty(t, line.Attrs)
}

// A demo never starts on the household of a normal server, nor a normal
// server on that of a demo: nothing is served and nothing is changed.
func TestADemoAndANormalServerNeverShareAHousehold(t *testing.T) {
	t.Parallel()
	run := func(databaseURL, mode string) error {
		cfg := serveConfig(t, databaseURL)
		cfg.Demo = demoConfig(mode).Demo
		logger, rec := logtest.New(t)
		ctx, cancel := context.WithTimeout(observability.WithLogger(t.Context(), logger), 60*time.Second)
		defer cancel()
		go func() {
			for ctx.Err() == nil && len(rec.Find("ready")) == 0 {
				time.Sleep(20 * time.Millisecond)
			}
			cancel()
		}()
		err := serve(ctx, cfg, "t")
		if err != nil {
			assert.Empty(t, rec.Find("listener bound"), "nothing was served")
		}
		assert.NotContains(t, rec.Text(), testPassword)
		return err
	}
	real := newAppStack(t, appConfig(testHTTPConfig()))
	real.newMember(t, "ada@example.com")
	members := real.rows(t, "members")
	for _, mode := range []string{config.DemoStore, config.DemoPublic} {
		err := run(real.pool.Config().ConnString(), mode)
		require.ErrorIs(t, err, service.ErrDemoOverRealHousehold)
		assert.Contains(t, err.Error(), "HOMEGANIZR_DEMO_MODE")
	}
	assert.Equal(t, members, real.rows(t, "members"))
	assert.Equal(t, 1, real.rows(t, "sessions"))
	require.NoError(t, run(real.pool.Config().ConnString(), ""))

	_, demoURL := testdb.Migrated(t)
	require.NoError(t, run(demoURL, config.DemoPublic))
	err := run(demoURL, "")
	require.ErrorIs(t, err, service.ErrRealOverDemoHousehold)
	assert.Contains(t, err.Error(), "HOMEGANIZR_DEMO_MODE")
	require.NoError(t, run(demoURL, config.DemoStore), "one kind of demo can become the other")
}
