package main

import (
	"context"
	"crypto/sha1" //nolint:gosec // RFC 6455 defines the accept key with SHA-1
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/getkin/kin-openapi/openapi3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// liveStack is the app stack served by a real HTTP server, with the server
// settings serve uses, so that WebSockets can be opened on it.
type liveStack struct {
	appStack
	host string
}

func newLiveStack(t *testing.T, cfg config.Config) liveStack {
	t.Helper()
	s := newAppStack(t, cfg)
	srv := httptest.NewUnstartedServer(s.public)
	srv.Config = newServer(observability.WithLogger(t.Context(), logtest.Discard()), s.public, cfg.HTTP)
	srv.Start()
	t.Cleanup(srv.Close)
	return liveStack{appStack: s, host: strings.TrimPrefix(srv.URL, "http://")}
}

// liveConfig is the app configuration with live settings fast enough for
// tests.
func liveConfig() config.Config {
	cfg := appConfig(testHTTPConfig())
	cfg.Live = config.LiveConfig{PingInterval: time.Minute, SessionCheckInterval: time.Minute, MaxConnectionsPerMember: 10, MaxConnections: 10000}
	return cfg
}

// sameOrigin is the Origin a browser on the app sends.
func (s liveStack) sameOrigin() string { return "http://" + s.host }

// dial opens the live connection with the session cookie c (none when nil)
// and the headers given as name, value pairs; Origin is the app's own unless
// given ("" leaves it out).
func (s liveStack) dial(t *testing.T, c *http.Cookie, headers ...string) (*websocket.Conn, *http.Response, error) {
	t.Helper()
	h := http.Header{}
	h.Set("Origin", s.sameOrigin())
	if c != nil {
		h.Set("Cookie", cookieHeader(c))
	}
	for i := 0; i+1 < len(headers); i += 2 {
		if headers[i+1] == "" {
			h.Del(headers[i])
			continue
		}
		h.Set(headers[i], headers[i+1])
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	ws, resp, err := websocket.Dial(ctx, "ws://"+s.host+"/api/v1/live", &websocket.DialOptions{HTTPHeader: h})
	if ws != nil {
		t.Cleanup(func() { _ = ws.CloseNow() })
	}
	return ws, resp, err
}

// open is dial that must succeed, and reads the hello.
func (s liveStack) open(t *testing.T, c *http.Cookie, headers ...string) *liveClient {
	t.Helper()
	ws, resp, err := s.dial(t, c, headers...)
	require.NoError(t, err)
	require.Equal(t, http.StatusSwitchingProtocols, resp.StatusCode)
	l := newLiveClient(t, ws)
	hello := l.next(t)
	require.Equal(t, "hello", hello.typ)
	h, err := hello.msg.AsWSHello()
	require.NoError(t, err)
	assert.Equal(t, "t", h.Version, "the version serve was given, as the version command prints it")
	return l
}

// handshake sends a WebSocket handshake by hand, with the session cookie c
// and the key given, from the app's own origin, and returns the answer.
func (s liveStack) handshake(t *testing.T, c *http.Cookie, key string) *http.Response {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	t.Cleanup(cancel)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+s.host+"/api/v1/live", nil)
	require.NoError(t, err)
	for name, value := range map[string]string{
		"Origin": s.sameOrigin(), "Cookie": cookieHeader(c), "Connection": "Upgrade", "Upgrade": "websocket",
		"Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": key,
	} {
		req.Header.Set(name, value)
	}
	resp, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = resp.Body.Close() })
	return resp
}

// refused is dial that must be refused, before any upgrade: it returns the
// status and the error answer.
func (s liveStack) refused(t *testing.T, c *http.Cookie, headers ...string) (int, gen.Error) {
	t.Helper()
	ws, resp, err := s.dial(t, c, headers...)
	require.Error(t, err)
	require.Nil(t, ws)
	require.NotNil(t, resp)
	assert.Empty(t, resp.Header.Get("Upgrade"), "no upgrade")
	body, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	var e gen.Error
	require.NoError(t, json.Unmarshal(body, &e), string(body))
	return resp.StatusCode, e
}

// liveClient reads a connection in the background, as a browser does: its
// reads also answer the server's pings. What it reads arrives in order: the
// messages, then the error that ended reading.
type liveClient struct {
	ws     *websocket.Conn
	events chan liveEvent
}

type liveEvent struct {
	msg liveMessage
	err error
}

type liveMessage struct {
	typ string
	raw []byte
	msg gen.WSMessage
}

func newLiveClient(t *testing.T, ws *websocket.Conn) *liveClient {
	t.Helper()
	l := &liveClient{ws: ws, events: make(chan liveEvent, 32)}
	ctx := t.Context()
	go func() {
		for {
			_, raw, err := ws.Read(ctx)
			if err != nil {
				l.events <- liveEvent{err: err}
				return
			}
			var m gen.WSMessage
			if err := json.Unmarshal(raw, &m); err != nil {
				l.events <- liveEvent{err: err}
				return
			}
			typ, _ := m.Discriminator()
			l.events <- liveEvent{msg: liveMessage{typ: typ, raw: raw, msg: m}}
		}
	}()
	return l
}

// next returns the next message, checked against the contract's WSMessage
// schema.
func (l *liveClient) next(t *testing.T) liveMessage {
	t.Helper()
	select {
	case e := <-l.events:
		require.NoError(t, e.err, "the connection ended instead")
		checkAgainstContract(t, e.msg.raw)
		return e.msg
	case <-time.After(5 * time.Second):
		t.Fatal("no message")
	}
	return liveMessage{}
}

// closedWith waits for the connection to end and returns the close code the
// server sent.
func (l *liveClient) closedWith(t *testing.T) websocket.StatusCode {
	t.Helper()
	select {
	case e := <-l.events:
		require.Error(t, e.err, "unexpected message before the close: %s", e.msg.raw)
		return websocket.CloseStatus(e.err)
	case <-time.After(5 * time.Second):
		t.Fatal("the connection was not closed")
		return 0
	}
}

// checkAgainstContract validates a message against the WSMessage schema of
// the contract: what the browser's generated schema will check.
func checkAgainstContract(t *testing.T, raw []byte) {
	t.Helper()
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	schema := spec.Components.Schemas["WSMessage"]
	require.NotNil(t, schema)
	var v any
	require.NoError(t, json.Unmarshal(raw, &v))
	assert.NoError(t, schema.Value.VisitJSON(v, openapi3.MultiErrors()), string(raw))
}

// signIn signs ada in again: a second session of the same member.
func (s liveStack) signIn(t *testing.T, email string) *http.Cookie {
	t.Helper()
	rec := s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, testPassword))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	c := sessionCookie(rec)
	require.NotNil(t, c)
	return c
}

// lastUsed is when the session behind c was last used, as stored.
func (s liveStack) lastUsed(t *testing.T, member string) time.Time {
	t.Helper()
	var at time.Time
	require.NoError(t, s.admin.QueryRow(t.Context(), "SELECT last_used_at FROM sessions WHERE member_id = $1", member).Scan(&at))
	return at.UTC()
}

// A member's change reaches every connection of theirs, the second one and
// the one on another session included, carrying the Me resource as the API
// returns it; another household receives nothing of it.
func TestLiveMeUpdatedReachesTheMemberOnly(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaPhone := s.signIn(t, "ada@example.com")
	bea := s.createHousehold(t, "bea@example.com", "en")

	first := s.open(t, ada)
	second := s.open(t, ada)
	phone := s.open(t, adaPhone)
	other := s.open(t, bea)

	rec := s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, "Cookie", cookieHeader(ada))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	want := decodeMe(t, rec)
	assert.Equal(t, want, decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(ada))))
	for _, l := range []*liveClient{first, second, phone} {
		m := l.next(t)
		require.Equal(t, "me.updated", m.typ)
		got, err := m.msg.AsWSMeUpdated()
		require.NoError(t, err)
		assert.Equal(t, want, got.Me)
	}

	// The other household's next message is its own: nothing of ada's came
	// before it.
	require.Equal(t, http.StatusOK, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"es"}`, "Cookie", cookieHeader(bea)).Code)
	m := other.next(t)
	require.Equal(t, "me.updated", m.typ)
	got, err := m.msg.AsWSMeUpdated()
	require.NoError(t, err)
	assert.Equal(t, "bea@example.com", got.Me.Member.Email)
	assert.Equal(t, gen.Language("es"), got.Me.Member.Language)

	// Logged with ids only; the published event at Debug with its audience.
	opened := s.logs.Find("live connection opened")
	require.Len(t, opened, 4)
	for _, l := range opened {
		assert.Equal(t, "INFO", l.Level)
		assert.NotEmpty(t, l.Str(observability.KeyRequestID))
		assert.NotEmpty(t, l.Str(observability.KeyHouseholdID))
		assert.NotEmpty(t, l.Str(observability.KeyMemberID))
	}
	published := s.logs.Find("live event published")
	require.Len(t, published, 2)
	assert.Equal(t, "DEBUG", published[0].Level)
	assert.Equal(t, "member", published[0].Str("audience"))
	assert.InDelta(t, 3, published[0].Attrs["audience_size"], 0)
	for _, c := range []*http.Cookie{ada, adaPhone, bea} {
		assert.NotContains(t, s.logs.Text(), c.Value, "a session never reaches the log")
	}
	assert.NotContains(t, s.logs.Text(), "ada@example.com")
	assert.Contains(t, s.scrape(t), "homeganizr_live_connections 4")
	assert.Contains(t, s.scrape(t), `homeganizr_live_events_delivered_total{type="me.updated"}`)

	// The handshake's own request line.
	var handshake []logtest.Line
	for _, l := range s.logs.Find("request") {
		if l.Str(observability.KeyRoute) == "/api/v1/live" {
			handshake = append(handshake, l)
		}
	}
	require.Len(t, handshake, 4)
	assert.InDelta(t, http.StatusSwitchingProtocols, handshake[0].Attrs[observability.KeyStatus], 0)
}

// Signing out ends that session's connections, and no other.
func TestLiveSignOutEndsOnlyThatSession(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaPhone := s.signIn(t, "ada@example.com")
	ended := s.open(t, ada)
	alsoEnded := s.open(t, ada)
	kept := s.open(t, adaPhone)

	require.Equal(t, http.StatusNoContent, s.call(t, http.MethodDelete, "/api/v1/session", "", "Cookie", cookieHeader(ada)).Code)
	for _, l := range []*liveClient{ended, alsoEnded} {
		assert.Equal(t, "session.ended", l.next(t).typ)
		assert.Equal(t, websocket.StatusNormalClosure, l.closedWith(t))
	}

	// The phone's connection is still open: it receives the next change.
	require.Equal(t, http.StatusOK, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, "Cookie", cookieHeader(adaPhone)).Code)
	assert.Equal(t, "me.updated", kept.next(t).typ)

	require.Eventually(t, func() bool { return len(s.logs.Find("live connection closed")) == 2 }, 5*time.Second, 5*time.Millisecond)
	for _, l := range s.logs.Find("live connection closed") {
		assert.Equal(t, "INFO", l.Level)
		assert.Equal(t, "session_ended", l.Str("close_reason"))
		assert.Contains(t, l.Attrs, observability.KeyDurationMS)
	}
}

// A session that runs out, or is deleted, while its connection is open ends
// the connection at the next check.
func TestLiveNoticesASessionThatEndedElsewhere(t *testing.T) {
	cfg := liveConfig()
	// Long enough for a check's transaction under -race: a check times
	// out after one interval, and three failures close the connection.
	cfg.Live.SessionCheckInterval = 100 * time.Millisecond
	s := newLiveStack(t, cfg)
	ada := s.createHousehold(t, "ada@example.com", "en")
	bea := s.createHousehold(t, "bea@example.com", "en")
	expiring := s.open(t, ada)
	deleted := s.open(t, bea)
	beaID := decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(bea))).Member.Id

	// Another instance signed bea out: her session row is gone.
	_, err := s.admin.Exec(t.Context(), "DELETE FROM sessions WHERE member_id = $1", beaID)
	require.NoError(t, err)
	assert.Equal(t, "session.ended", deleted.next(t).typ)
	assert.Equal(t, websocket.StatusNormalClosure, deleted.closedWith(t))

	// Ada's runs out.
	s.clock.Advance(31 * 24 * time.Hour)
	assert.Equal(t, "session.ended", expiring.next(t).typ)
	assert.Equal(t, websocket.StatusNormalClosure, expiring.closedWith(t))
	assert.Equal(t, 0, s.rows(t, "sessions"), "the expired session was deleted, as a request would")
}

// Staying connected is not a use of the session: the checks never push its
// end back. Opening the connection, like any request, is.
func TestLiveSessionChecksDoNotRenewTheSession(t *testing.T) {
	cfg := liveConfig()
	// Long enough for a check's transaction under -race: a check times
	// out after one interval, and three failures close the connection.
	cfg.Live.SessionCheckInterval = 100 * time.Millisecond
	s := newLiveStack(t, cfg)
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(ada))).Member.Id.String()
	start := s.lastUsed(t, adaID)
	l := s.open(t, ada)

	checks := func() int {
		n := 0
		for _, line := range s.logs.Find("repository call") {
			if line.Str(observability.KeyRepository) == "session" && line.Str(observability.KeyOperation) == "Get" {
				n++
			}
		}
		return n
	}
	s.clock.Advance(2 * time.Hour)
	before := checks()
	require.Eventually(t, func() bool { return checks() >= before+5 }, 5*time.Second, time.Millisecond, "the connection checks its session")
	assert.Equal(t, start, s.lastUsed(t, adaID), "checked five times, two hours on, and not renewed")

	// A request is a use: it renews.
	require.Equal(t, http.StatusOK, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, "Cookie", cookieHeader(ada)).Code)
	assert.Equal(t, "me.updated", l.next(t).typ, "the connection stayed open")
	assert.Equal(t, start.Add(2*time.Hour), s.lastUsed(t, adaID))

	// So does opening a connection.
	s.clock.Advance(2 * time.Hour)
	s.open(t, ada)
	assert.Equal(t, start.Add(4*time.Hour), s.lastUsed(t, adaID))
}

// The upgrade is refused with 403 unless the browser says the request comes
// from the app's own origin, before the session is even looked at; a
// request with neither Origin nor Sec-Fetch-Site does not come from a
// browser and is let through, as for any other request.
func TestLiveRefusesOtherOrigins(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	adaID := decodeMe(t, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(ada))).Member.Id.String()
	s.clock.Advance(2 * time.Hour)
	start := s.lastUsed(t, adaID)

	for name, headers := range map[string][]string{
		"another site":            {"Origin", "https://elsewhere.example"},
		"another port":            {"Origin", "http://127.0.0.1:1"},
		"an opaque origin":        {"Origin", "null"},
		"a cross-site fetch":      {"Sec-Fetch-Site", "cross-site"},
		"a sibling subdomain":     {"Sec-Fetch-Site", "same-site"},
		"no Origin, cross-site":   {"Origin", "", "Sec-Fetch-Site", "cross-site"},
		"same Origin, cross-site": {"Sec-Fetch-Site", "cross-site", "Origin", s.sameOrigin()},
	} {
		t.Run(name, func(t *testing.T) {
			status, e := s.refused(t, ada, headers...)
			assert.Equal(t, http.StatusForbidden, status)
			assert.Equal(t, "cross_origin", e.Code)
			status, e = s.refused(t, nil, headers...)
			assert.Equal(t, http.StatusForbidden, status, "refused before the session is looked at")
			assert.Equal(t, "cross_origin", e.Code)
		})
	}
	assert.Equal(t, start, s.lastUsed(t, adaID), "another site cannot make the server renew the session")
	refusals := s.logs.Find("request refused")
	require.NotEmpty(t, refusals)
	assert.Equal(t, "WARN", refusals[0].Level)
	assert.Equal(t, "cross_origin", refusals[0].Str(observability.KeyRule))
	assert.Empty(t, s.logs.Find("live connection opened"))

	// The app's own pages, and clients that are not browsers.
	s.open(t, ada)
	s.open(t, ada, "Sec-Fetch-Site", "same-origin")
	s.open(t, ada, "Origin", "", "Sec-Fetch-Site", "same-origin")
	s.open(t, ada, "Origin", "")
}

// Without a session the answer is 401, before any upgrade; a request that
// is not a WebSocket handshake is refused with 400.
func TestLiveNeedsASignedInMember(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	status, e := s.refused(t, nil)
	assert.Equal(t, http.StatusUnauthorized, status)
	assert.Equal(t, "not_signed_in", e.Code)

	made := &http.Cookie{Name: s.cookieName, Value: strings.Repeat("A", 43)}
	status, e = s.refused(t, made)
	assert.Equal(t, http.StatusUnauthorized, status)
	assert.Equal(t, "not_signed_in", e.Code)

	ada := s.createHousehold(t, "ada@example.com", "en")
	rec := s.call(t, http.MethodGet, "/api/v1/live", "", "Cookie", cookieHeader(ada))
	assert.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Equal(t, "invalid_request", decodeError(t, rec).Code)
	assert.Empty(t, s.logs.Find("live connection opened"))
}

// A handshake whose key is not the base64 of 16 bytes is refused by the
// app, 400 invalid_request in the usual shape, never by the WebSocket
// library's plain text quoting the key; it is a refusal (Warn), not an
// Error, and the key is not logged.
func TestLiveRefusesAMalformedKey(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	for name, key := range map[string]string{
		"24 characters ending in ==, not base64": "<b>!!injected!!!!!</b>==",
		"base64 of 15 bytes":                     base64.StdEncoding.EncodeToString(make([]byte, 15)),
		"base64 of 17 bytes":                     base64.StdEncoding.EncodeToString(make([]byte, 17)),
	} {
		t.Run(name, func(t *testing.T) {
			resp := s.handshake(t, ada, key)
			assert.Equal(t, http.StatusBadRequest, resp.StatusCode)
			assert.Equal(t, "application/json", resp.Header.Get("Content-Type"))
			body, err := io.ReadAll(resp.Body)
			require.NoError(t, err)
			assert.NotContains(t, string(body), key)
			var e gen.Error
			require.NoError(t, json.Unmarshal(body, &e), string(body))
			assert.Equal(t, "invalid_request", e.Code)
		})
	}
	assert.Empty(t, s.logs.AtLevel("ERROR"))
	refusals := s.logs.Find("request refused")
	require.Len(t, refusals, 3)
	for _, l := range refusals {
		assert.Equal(t, "WARN", l.Level)
		assert.Equal(t, "invalid_request", l.Str(observability.KeyRule))
	}
	assert.NotContains(t, s.logs.Text(), "injected")
	assert.Empty(t, s.logs.Find("live connection opened"))
}

// The 101 answer is a real upgrade, never a bare status: it carries the
// accept key RFC 6455 derives from the request's, and the connection then
// speaks WebSocket.
func TestLiveUpgradesForReal(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	key := base64.StdEncoding.EncodeToString([]byte("sixteen byte key"))
	resp := s.handshake(t, ada, key)
	require.Equal(t, http.StatusSwitchingProtocols, resp.StatusCode)
	sum := sha1.Sum([]byte(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")) //nolint:gosec // see the import
	assert.Equal(t, base64.StdEncoding.EncodeToString(sum[:]), resp.Header.Get("Sec-WebSocket-Accept"))
	assert.True(t, strings.EqualFold(resp.Header.Get("Upgrade"), "websocket"))
	require.Eventually(t, func() bool { return len(s.logs.Find("live connection opened")) == 1 }, 5*time.Second, 5*time.Millisecond)
}

// A member holds at most live.max-connections-per-member connections; one
// more is refused with 429 until one closes.
func TestLiveLimitsConnectionsPerMember(t *testing.T) {
	cfg := liveConfig()
	cfg.Live.MaxConnectionsPerMember = 2
	s := newLiveStack(t, cfg)
	ada := s.createHousehold(t, "ada@example.com", "en")
	bea := s.createHousehold(t, "bea@example.com", "en")
	first := s.open(t, ada)
	s.open(t, ada)

	status, e := s.refused(t, ada)
	assert.Equal(t, http.StatusTooManyRequests, status)
	assert.Equal(t, "too_many_connections", e.Code)
	s.open(t, bea)

	require.NoError(t, first.ws.Close(websocket.StatusNormalClosure, ""))
	require.Eventually(t, func() bool {
		ws, _, err := s.dial(t, ada)
		if err == nil {
			_ = ws.CloseNow()
		}
		return err == nil
	}, 5*time.Second, 10*time.Millisecond, "a closed connection frees its place")
}

// The browser sends no messages: a data frame closes the connection.
func TestLiveClosesOnAMessageFromTheBrowser(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	l := s.open(t, ada)
	require.NoError(t, l.ws.Write(t.Context(), websocket.MessageText, []byte(`{"type":"hello"}`)))
	assert.Equal(t, websocket.StatusPolicyViolation, l.closedWith(t))
	require.Eventually(t, func() bool { return len(s.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "client_message", s.logs.One("live connection closed").Str("close_reason"))
}

// A frame larger than the read limit closes the connection too, with the
// same code: the server reads its header and never its payload.
func TestLiveLimitsWhatTheBrowserSends(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	l := s.open(t, ada)
	// Small enough to be written whole whatever the server does, larger
	// than the 512-byte limit.
	require.NoError(t, l.ws.Write(t.Context(), websocket.MessageBinary, make([]byte, 2<<10)))
	assert.Equal(t, websocket.StatusPolicyViolation, l.closedWith(t))
	require.Eventually(t, func() bool { return len(s.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "client_message", s.logs.One("live connection closed").Str("close_reason"))
}

// On shutdown every connection is closed with "going away".
func TestLiveShutdownClosesConnections(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	ada := s.createHousehold(t, "ada@example.com", "en")
	bea := s.createHousehold(t, "bea@example.com", "en")
	a := s.open(t, ada)
	b := s.open(t, bea)
	s.stopHub()
	assert.Equal(t, websocket.StatusGoingAway, a.closedWith(t))
	assert.Equal(t, websocket.StatusGoingAway, b.closedWith(t))
	assert.InDelta(t, 2, s.logs.One("live connections closed").Attrs["connections"], 0)

	// The hub has stopped: a handshake now is refused, never upgraded.
	status, e := s.refused(t, ada)
	assert.Equal(t, http.StatusServiceUnavailable, status)
	assert.Equal(t, "unavailable", e.Code)
}

// The instance holds at most live.max-connections connections, all
// households together; one more is refused with 503 until one closes. The
// refusals are logged at most once a minute, not one line each.
func TestLiveLimitsConnectionsPerInstance(t *testing.T) {
	cfg := liveConfig()
	cfg.Live.MaxConnections = 2
	s := newLiveStack(t, cfg)
	ada := s.createHousehold(t, "ada@example.com", "en")
	bea := s.createHousehold(t, "bea@example.com", "en")
	cyd := s.createHousehold(t, "cyd@example.com", "en")
	first := s.open(t, ada)
	s.open(t, bea)

	for _, c := range []*http.Cookie{cyd, ada, cyd} {
		status, e := s.refused(t, c)
		assert.Equal(t, http.StatusServiceUnavailable, status)
		assert.Equal(t, "unavailable", e.Code)
	}
	warn := s.logs.One("live connections at the instance limit: refused")
	assert.Equal(t, "WARN", warn.Level)
	assert.InDelta(t, 1, warn.Attrs[observability.KeyCount], 0)
	assert.InDelta(t, 2, warn.Attrs["limit"], 0)
	assert.Empty(t, s.logs.Find("request refused"), "no refusal line per handshake")
	assert.Empty(t, s.logs.AtLevel("ERROR"))

	require.NoError(t, first.ws.Close(websocket.StatusNormalClosure, ""))
	require.Eventually(t, func() bool {
		ws, _, err := s.dial(t, cyd)
		if err == nil {
			_ = ws.CloseNow()
		}
		return err == nil
	}, 5*time.Second, 10*time.Millisecond, "a closed connection frees its place")
}

// The connection outlives the request deadline and the server's read and
// write timeouts, which stay in force for every other request; it answers
// the server's pings and stays open.
func TestLiveOutlivesTheRequestTimeouts(t *testing.T) {
	cfg := liveConfig()
	cfg.HTTP.RequestTimeout = 100 * time.Millisecond
	cfg.HTTP.ReadTimeout = 150 * time.Millisecond
	cfg.HTTP.WriteTimeout = 150 * time.Millisecond
	cfg.Live.PingInterval = 20 * time.Millisecond
	s := newLiveStack(t, cfg)
	ada := s.createHousehold(t, "ada@example.com", "en")
	l := s.open(t, ada)

	time.Sleep(400 * time.Millisecond) // several deadlines, timeouts and pings long
	require.Equal(t, http.StatusOK, s.call(t, http.MethodPatch, "/api/v1/me", `{"language":"fr"}`, "Cookie", cookieHeader(ada)).Code)
	assert.Equal(t, "me.updated", l.next(t).typ)
	assert.Empty(t, s.logs.Find("request deadline exceeded"))
	assert.Empty(t, s.logs.Find("live connection closed"))
}
