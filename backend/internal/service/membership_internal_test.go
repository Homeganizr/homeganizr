package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func TestFreeColourIsTheFirstUntaken(t *testing.T) {
	members := func(colours ...string) []store.Member {
		out := make([]store.Member, len(colours))
		for i, c := range colours {
			out[i] = store.Member{Colour: c}
		}
		return out
	}
	for _, c := range []struct {
		taken []string
		want  string
		ok    bool
	}{
		{nil, "magenta", true},
		{[]string{"magenta"}, "yellow", true},
		{[]string{"magenta", "lime"}, "yellow", true},
		{[]string{"yellow", "magenta", "violet"}, "lime", true},
		{[]string{"sky", "violet", "lime", "yellow", "magenta"}, "", false},
	} {
		got, ok := freeColour(members(c.taken...))
		assert.Equal(t, c.ok, ok, c.taken)
		assert.Equal(t, c.want, got, c.taken)
	}
	assert.Len(t, MemberColours, MaxHouseholdPeople, "one colour for each person a household can hold")
}

func TestInviteLifetimeInDays(t *testing.T) {
	assert.Equal(t, 7, lifetimeDays(DefaultInviteLifetime))
	assert.Equal(t, 1, lifetimeDays(time.Hour), "never less than a day")
	assert.Equal(t, 2, lifetimeDays(25*time.Hour), "rounded up")
	assert.Equal(t, 3, lifetimeDays(72*time.Hour))
}

func TestTheInviteEmail(t *testing.T) {
	s := &MembershipService{mail: &Confirmations{origin: "https://web.example.test"}}
	job := inviteDelivery{email: "kim@example.com", token: "tok", name: "Kim <b>", inviter: "Ada & co", language: "fr", days: 7}

	free := s.message(job, false)
	assert.Equal(t, "kim@example.com", free.To)
	assert.Equal(t, "https://web.example.test/join#token=tok", free.Link, "the token travels in the fragment only")
	assert.NotEmpty(t, free.LinkText)
	assert.Contains(t, free.Text, "Kim <b>")
	assert.Contains(t, free.Text, "Ada & co")
	assert.Contains(t, free.Text, "7")
	assert.NotContains(t, free.Text, "Hello", "in the inviter's language")

	used := s.message(job, true)
	assert.Empty(t, used.Link, "an address with an account is never sent a link")
	assert.Empty(t, used.LinkText)
	assert.NotContains(t, used.Text, "tok")
	assert.Contains(t, used.Text, "Kim <b>")
	assert.Equal(t, free.Subject, used.Subject, "the same subject either way")

	en := s.message(inviteDelivery{email: "kim@example.com", token: "tok", name: "Kim", inviter: "Ada", language: "de", days: 1}, false)
	require.Contains(t, en.Text, "Hello Kim", "a language the app lacks falls back to English")
	assert.Contains(t, en.Text, "1 day.", "the singular")
}
