package service

import (
	"context"
	"net/url"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// noTwoStep is a household where nobody has two-step sign-in on.
type noTwoStep struct{ store.TwoStepRepository }

func (noTwoStep) Get(context.Context, uuid.UUID) (store.TwoStep, error) {
	return store.TwoStep{}, store.ErrNotFound
}

func (noTwoStep) DeleteExpiredSetups(context.Context, time.Time, int) (int64, error) { return 0, nil }

func (noTwoStep) DeleteExpiredSecondSteps(context.Context, time.Time, int) (int64, error) {
	return 0, nil
}

// The test vectors of RFC 6238 (appendix B, SHA-1), of which the last six
// digits are the code of six digits.
func TestTheCodesAreThoseOfTheStandard(t *testing.T) {
	t.Parallel()
	secret := []byte("12345678901234567890")
	for at, want := range map[int64]string{
		59: "287082", 1111111109: "081804", 1111111111: "050471", 1234567890: "005924", 2000000000: "279037", 20000000000: "353130",
	} {
		assert.Equal(t, want, totpCode(secret, totpStep(time.Unix(at, 0))), at)
	}
}

func TestACodeIsTakenOneStepAroundAndOnce(t *testing.T) {
	t.Parallel()
	secret := []byte("12345678901234567890")
	now := time.Unix(1_800_000_015, 0)
	step := totpStep(now)
	for off, taken := range map[int64]bool{-3: false, -2: false, -1: true, 0: true, 1: true, 2: false, 3: false} {
		got, ok := matchTOTP(secret, totpCode(secret, step+off), now, 0)
		assert.Equal(t, taken, ok, off)
		if taken {
			assert.Equal(t, step+off, got)
		}
	}
	_, ok := matchTOTP(secret, totpCode(secret, step), now, step)
	assert.False(t, ok, "the last one accepted")
	_, ok = matchTOTP(secret, totpCode(secret, step-1), now, step)
	assert.False(t, ok, "one before it")
	_, ok = matchTOTP(secret, totpCode(secret, step+1), now, step)
	assert.True(t, ok, "one after it")
}

func TestHowACodeIsTyped(t *testing.T) {
	t.Parallel()
	for typed, want := range map[string]string{"123456": "123456", " 123 456 ": "123456", "123-456": "123456"} {
		got, ok := appCode(typed)
		assert.True(t, ok, typed)
		assert.Equal(t, want, got)
	}
	for _, typed := range []string{"", "12345", "1234567", "12345a", "+12345", "१२३४५६", "ABCD-EFGH-IJKL-MNOP"} {
		_, ok := appCode(typed)
		assert.False(t, ok, typed)
	}
}

func TestRecoveryCodes(t *testing.T) {
	t.Parallel()
	codes, hashes, err := newRecoveryCodes()
	require.NoError(t, err)
	require.Len(t, codes, recoveryCodes)
	seen := map[string]bool{}
	for i, code := range codes {
		assert.Regexp(t, `^([A-Z2-7]{4}-){3}[A-Z2-7]{4}$`, code)
		assert.False(t, seen[code])
		seen[code] = true
		for _, typed := range []string{code, " " + code + " ", plainCode(code)} {
			hash, ok := recoveryCodeHash(typed)
			assert.True(t, ok)
			assert.Equal(t, hashes[i], hash)
		}
	}
	_, ok := recoveryCodeHash("ABCD")
	assert.False(t, ok)
}

func TestTheAddressForAnAuthenticatorApp(t *testing.T) {
	t.Parallel()
	u, err := url.Parse(totpURI([]byte("12345678901234567890"), "ada+home@example.com"))
	require.NoError(t, err)
	assert.Equal(t, "otpauth", u.Scheme)
	assert.Equal(t, "totp", u.Host)
	assert.Equal(t, "/Homeganizr:ada%2Bhome%40example.com", u.EscapedPath())
	assert.Equal(t, url.Values{
		"secret": {"GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"}, "issuer": {"Homeganizr"}, "algorithm": {"SHA1"}, "digits": {"6"}, "period": {"30"},
	}, u.Query())
}

// onTwoStep is a household where everybody has it on.
type onTwoStep struct{ store.TwoStepRepository }

func (onTwoStep) Get(context.Context, uuid.UUID) (store.TwoStep, error) {
	at := time.Unix(1, 0)
	return store.TwoStep{ConfirmedAt: &at}, nil
}

// Whatever starts a session goes through startSession, which starts none for a
// member who has two-step sign-in on. The store has no other method here: any
// write would panic.
func TestNoSessionStartsWithoutTheSecondStep(t *testing.T) {
	t.Parallel()
	s := NewAccountService(AccountDeps{TwoStep: onTwoStep{}, Now: time.Now}, AccountConfig{})
	_, err := s.startSession(t.Context(), uuid.New(), []byte("hash"), time.Now(), nil)
	require.ErrorIs(t, err, errSecondStepSkipped)
}

// The wait after wrong codes grows up to a day, and never ends for good.
func TestHowLongCodesWait(t *testing.T) {
	t.Parallel()
	for wrong, want := range map[int]time.Duration{
		0: 0, 9: 0, 10: 15 * time.Minute, 11: 30 * time.Minute, 12: time.Hour, 16: 16 * time.Hour, 17: 24 * time.Hour, 18: 24 * time.Hour, 1 << 30: 24 * time.Hour,
	} {
		assert.Equal(t, want, codeWait(wrong), wrong)
	}
}
