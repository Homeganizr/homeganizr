package service

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha1" //nolint:gosec // the hash that every authenticator app uses (RFC 6238); as an HMAC it is not weakened by collisions
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base32"
	"encoding/binary"
	"fmt"
	"net/url"
	"strings"
	"time"
)

// The codes of an authenticator app (RFC 6238), as every app makes them by
// default: 6 digits, a new one every 30 seconds, HMAC-SHA-1. A code of the step
// before or after is taken too, for a clock that is a little off.
const (
	totpDigits    = 6
	totpModulo    = 1_000_000
	totpPeriod    = 30 * time.Second
	totpTolerance = 1
	totpSecretLen = 20
	totpIssuer    = "Homeganizr"
)

// The recovery codes of a member: each is 80 random bits, written in base32
// (no 0, 1, 8 or 9) in four groups of four. That many bits cannot be guessed
// from a stolen hash, so a plain SHA-256 keeps them.
const (
	recoveryCodes      = 10
	recoveryCodeBytes  = 10
	recoveryCodeLength = 16
	recoveryCodeGroup  = 4
)

var base32Plain = base32.StdEncoding.WithPadding(base32.NoPadding)

func newTOTPSecret() ([]byte, error) {
	secret := make([]byte, totpSecretLen)
	if _, err := rand.Read(secret); err != nil {
		return nil, fmt.Errorf("two-step secret: %w", err)
	}
	return secret, nil
}

// totpStep is the time step at.
func totpStep(at time.Time) int64 { return at.Unix() / int64(totpPeriod/time.Second) }

// totpCode is the code of secret for a time step.
func totpCode(secret []byte, step int64) string {
	mac := hmac.New(sha1.New, secret)
	var counter [8]byte
	binary.BigEndian.PutUint64(counter[:], uint64(step)) //nolint:gosec // a time step after 1970
	_, _ = mac.Write(counter[:])                         // a hash never fails to write
	sum := mac.Sum(nil)
	offset := sum[len(sum)-1] & 0x0f
	value := binary.BigEndian.Uint32(sum[offset:]) & 0x7fffffff
	return fmt.Sprintf("%0*d", totpDigits, value%totpModulo)
}

// matchTOTP is the time step whose code is code, among those taken at now and
// after last, the last one accepted: no code is accepted twice. false for none.
// Every step is compared, so that the time taken says nothing.
func matchTOTP(secret []byte, code string, now time.Time, last int64) (int64, bool) {
	var (
		found   int64
		matched bool
	)
	current := totpStep(now)
	for step := current - totpTolerance; step <= current+totpTolerance; step++ {
		same := subtle.ConstantTimeCompare([]byte(totpCode(secret, step)), []byte(code)) == 1
		if same && step > last && !matched {
			found, matched = step, true
		}
	}
	return found, matched
}

// appCode tells whether typed, without its spaces and hyphens, has the form of
// an authenticator app's code.
func appCode(typed string) (string, bool) {
	code := plainCode(typed)
	if len(code) != totpDigits || strings.Trim(code, "0123456789") != "" {
		return "", false
	}
	return code, true
}

// totpURI is the address an authenticator app reads the secret from.
func totpURI(secret []byte, email string) string {
	label := strings.ReplaceAll(url.QueryEscape(email), "+", "%20")
	return fmt.Sprintf("otpauth://totp/%s:%s?secret=%s&issuer=%s&algorithm=SHA1&digits=%d&period=%d",
		totpIssuer, label, base32Plain.EncodeToString(secret), totpIssuer, totpDigits, int(totpPeriod/time.Second))
}

// newRecoveryCodes returns a member's recovery codes as they are shown, once,
// and the hashes that are stored.
func newRecoveryCodes() (codes []string, hashes [][]byte, err error) {
	for range recoveryCodes {
		raw := make([]byte, recoveryCodeBytes)
		if _, err := rand.Read(raw); err != nil {
			return nil, nil, fmt.Errorf("recovery code: %w", err)
		}
		plain := base32Plain.EncodeToString(raw)
		var groups []string
		for i := 0; i < len(plain); i += recoveryCodeGroup {
			groups = append(groups, plain[i:i+recoveryCodeGroup])
		}
		sum := sha256.Sum256([]byte(plain))
		codes, hashes = append(codes, strings.Join(groups, "-")), append(hashes, sum[:])
	}
	return codes, hashes, nil
}

// recoveryCodeHash is the stored hash of a recovery code as typed, or false
// when it cannot be one.
func recoveryCodeHash(typed string) ([]byte, bool) {
	code := plainCode(typed)
	if len(code) != recoveryCodeLength {
		return nil, false
	}
	sum := sha256.Sum256([]byte(code))
	return sum[:], true
}
