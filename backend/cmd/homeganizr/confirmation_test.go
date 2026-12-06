package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

const (
	requestConfirmationPath = "/api/v1/household-confirmations"
	confirmHouseholdPath    = requestConfirmationPath + "/confirm"
)

type capturedMail chan mail.Message

func (m capturedMail) Send(ctx context.Context, message mail.Message) error {
	select {
	case m <- message:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (m capturedMail) receive(t *testing.T) mail.Message {
	t.Helper()
	select {
	case message := <-m:
		return message
	case <-time.After(5 * time.Second):
		t.Fatal("the delivery worker did not send an email")
		return mail.Message{}
	}
}

func confirmBody(t *testing.T, token, password string) string {
	t.Helper()
	body, err := json.Marshal(map[string]string{"token": token, "password": password})
	require.NoError(t, err)
	return string(body)
}

func acceptedSignup(t *testing.T, rec *httptest.ResponseRecorder) {
	t.Helper()
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	assert.Empty(t, rec.Body.String())
	assert.Empty(t, rec.Header().Values("Set-Cookie"))
}

func confirmationToken(t *testing.T, message mail.Message) string {
	t.Helper()
	token, ok := strings.CutPrefix(message.Link, "https://web.example.test/confirm#token=")
	require.True(t, ok, "confirmation email uses the public web origin and keeps the token in the fragment")
	require.Equal(t, 43, len(token))
	return token
}

func TestHouseholdConfirmationJourney(t *testing.T) {
	messages := make(capturedMail, 4)
	s := newAppStackWithSender(t, appConfig(testHTTPConfig()), cheapHashing, messages)
	const email = "new-member@example.test"
	body := householdBody(t, "  New Member  ", email, testPassword, "Europe/Paris")

	rec := s.call(t, http.MethodPost, requestConfirmationPath, body, "Origin", "https://different.example.test")
	require.Equal(t, http.StatusForbidden, rec.Code)
	assert.Equal(t, "cross_origin", decodeError(t, rec).Code)
	assert.Zero(t, s.rows(t, "pending_household_confirmations"))

	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath, body,
		"Accept-Language", "fr-CA, en;q=0.1", "Cookie", s.cookieName+"=stale"))
	message := messages.receive(t)
	token := confirmationToken(t, message)
	raw, err := base64.RawURLEncoding.DecodeString(token)
	require.NoError(t, err)
	hash := sha256.Sum256(raw)
	var storedToken []byte
	var storedPassword string
	require.NoError(t, s.admin.QueryRow(t.Context(),
		"SELECT token_hash, password_hash FROM pending_household_confirmations").Scan(&storedToken, &storedPassword))
	assert.Equal(t, hash[:], storedToken)
	assert.True(t, strings.HasPrefix(storedPassword, "$argon2id$"))
	assert.Zero(t, s.rows(t, "households"))
	assert.Zero(t, s.rows(t, "credentials"))
	assert.Zero(t, s.rows(t, "sessions"))
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, testPassword)).Code)
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", s.cookieName+"="+token).Code)
	assert.Equal(t, http.StatusUnauthorized, s.call(t, http.MethodGet, "/api/v1/live", "", "Cookie", s.cookieName+"="+token).Code)

	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath, body))
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"), "the cooldown suppresses another attempt")

	rec = s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, token, testPassword), "Sec-Fetch-Site", "same-site")
	require.Equal(t, http.StatusForbidden, rec.Code)
	assert.Equal(t, "cross_origin", decodeError(t, rec).Code)
	rec = s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, token, "wrong password"))
	require.Equal(t, http.StatusUnprocessableEntity, rec.Code)
	assert.Equal(t, "confirmation_password_mismatch", decodeError(t, rec).Code)
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"))

	rec = s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, token, testPassword))
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	cookie := sessionCookie(rec)
	require.NotNil(t, cookie)
	member := decodeMe(t, rec)
	assert.Equal(t, "New Member", member.Member.Name)
	assert.Equal(t, "fr", string(member.Member.Language))
	assert.Equal(t, "Europe/Paris", member.Household.TimeZone)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodGet, "/api/v1/me", "", "Cookie", cookieHeader(cookie)).Code)
	assert.Equal(t, http.StatusOK, s.call(t, http.MethodPost, "/api/v1/session", signInBody(t, email, testPassword)).Code)
	assert.Zero(t, s.rows(t, "pending_household_confirmations"))

	rec = s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, token, testPassword))
	require.Equal(t, http.StatusGone, rec.Code)
	assert.Equal(t, "confirmation_link_unusable", decodeError(t, rec).Code)

	s.clock.Advance(time.Minute)
	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath, body, "Cookie", cookieHeader(cookie)))
	assert.Equal(t, "https://web.example.test/signin", messages.receive(t).Link)
	logs := s.logs.Text()
	for _, secret := range []string{email, token, testPassword, message.Subject, message.Text} {
		assert.False(t, strings.Contains(logs, secret), "logs must omit signup and message data")
	}
}

func TestHouseholdConfirmationAttemptsAreIndependent(t *testing.T) {
	messages := make(capturedMail, 4)
	s := newAppStackWithSender(t, appConfig(testHTTPConfig()), cheapHashing, messages)
	const email = "same-mailbox@example.test"
	const secondPassword = "different password"
	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath, householdBody(t, "First", email, testPassword, "UTC")))
	first := confirmationToken(t, messages.receive(t))
	s.clock.Advance(time.Minute)
	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath, householdBody(t, "Second", email, secondPassword, "UTC")))
	second := confirmationToken(t, messages.receive(t))
	require.True(t, first != second, "the attempts have distinct tokens")
	require.Equal(t, http.StatusUnprocessableEntity, s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, second, testPassword)).Code)
	require.Equal(t, http.StatusCreated, s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, second, secondPassword)).Code)

	rec := s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, first, testPassword))
	require.Equal(t, http.StatusGone, rec.Code, rec.Body.String())
	assert.Empty(t, rec.Header().Values("Set-Cookie"))
	assert.Equal(t, 1, s.rows(t, "households"))
	assert.Equal(t, 1, s.rows(t, "credentials"))
	assert.Equal(t, 1, s.rows(t, "sessions"))
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"), "the failed transaction rolls the claim back")

	_, err := s.admin.Exec(t.Context(), "UPDATE pending_household_confirmations SET created_at = now() - interval '25 hours', expires_at = now() - interval '1 hour'")
	require.NoError(t, err)
	require.Equal(t, http.StatusGone, s.call(t, http.MethodPost, confirmHouseholdPath, confirmBody(t, first, testPassword)).Code)
	swept, err := s.sweeper.Accounts.Sweep(t.Context())
	require.NoError(t, err)
	assert.EqualValues(t, 1, swept.Confirmations)
	assert.Zero(t, s.rows(t, "pending_household_confirmations"))
}

func TestHouseholdConfirmationQueueSaturationAllowsRetry(t *testing.T) {
	messages := make(capturedMail)
	s := newAppStackWithSender(t, appConfig(testHTTPConfig()), cheapHashing, messages)
	signup := func(email string) *httptest.ResponseRecorder {
		return s.call(t, http.MethodPost, requestConfirmationPath, householdBody(t, "New member", email, testPassword, "UTC"))
	}
	const recipient = "retry@example.test"
	const cooling = "cooling@example.test"
	acceptedSignup(t, signup(cooling))
	for i := range 15 {
		acceptedSignup(t, signup(fmt.Sprintf("queued-%d@example.test", i)))
	}
	acceptedSignup(t, signup(cooling))
	rec := signup(recipient)
	require.Equal(t, http.StatusServiceUnavailable, rec.Code)
	assert.Equal(t, "unavailable", decodeError(t, rec).Code)
	assert.Empty(t, rec.Header().Values("Set-Cookie"))
	assert.Equal(t, 16, s.rows(t, "pending_household_confirmations"))

	// Seeing the second send guarantees the first job returned its slot.
	messages.receive(t)
	messages.receive(t)
	acceptedSignup(t, signup(recipient))
	assert.Equal(t, 17, s.rows(t, "pending_household_confirmations"))
}

func TestHouseholdConfirmationLimitsAttemptsForOneToken(t *testing.T) {
	messages := make(capturedMail, 1)
	s := newAppStackWithSender(t, appConfig(testHTTPConfig()), cheapHashing, messages)
	acceptedSignup(t, s.call(t, http.MethodPost, requestConfirmationPath,
		householdBody(t, "New member", "attempts@example.test", testPassword, "UTC")))
	token := confirmationToken(t, messages.receive(t))
	wrong := confirmBody(t, token, "wrong password")
	for range 10 {
		require.Equal(t, http.StatusUnprocessableEntity, s.call(t, http.MethodPost, confirmHouseholdPath, wrong).Code)
	}
	right := confirmBody(t, token, testPassword)
	rec := s.call(t, http.MethodPost, confirmHouseholdPath, right)
	require.Equal(t, http.StatusTooManyRequests, rec.Code)
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	assert.Equal(t, 1, s.rows(t, "pending_household_confirmations"))

	s.clock.Advance(time.Hour)
	require.Equal(t, http.StatusCreated, s.call(t, http.MethodPost, confirmHouseholdPath, right).Code)
}
