package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

// The reset email is in the member's language, states how long the link
// lasts, in hours when the lifetime is whole hours and otherwise in minutes,
// says that doing nothing leaves the password as it is, and carries the
// token in the fragment of the public origin's reset screen.
func TestThePasswordResetEmail(t *testing.T) {
	for name, c := range map[string]struct {
		language string
		lifetime time.Duration
		subject  string
		lasts    string
		nothing  string
		linkText string
	}{
		"english, an hour":    {"en", time.Hour, "Choose a new password for Homeganizr", "expires in 1 hour.", "your password stays as it is.", "Choose a new password"},
		"french, two hours":   {"fr", 2 * time.Hour, "Choisis un nouveau mot de passe pour Homeganizr", "expire dans 2 heures.", "ton mot de passe reste le même.", "Choisis un nouveau mot de passe"},
		"spanish, 90 minutes": {"es", 90 * time.Minute, "Elige una contraseña nueva para Homeganizr", "caduca en 90 minutos.", "tu contraseña sigue siendo la misma.", "Elige una contraseña nueva"},
		"unknown language":    {"de", time.Hour, "Choose a new password for Homeganizr", "expires in 1 hour.", "your password stays as it is.", "Choose a new password"},
	} {
		t.Run(name, func(t *testing.T) {
			s := &PasswordResetService{mail: &Confirmations{origin: "https://home.example"}, cfg: PasswordResetConfig{Lifetime: c.lifetime}}
			m := s.message(passwordResetDelivery{email: "ada@example.com", token: "the-token"}, c.language)
			assert.Equal(t, "ada@example.com", m.To)
			assert.Equal(t, c.subject, m.Subject)
			assert.Contains(t, m.Text, c.lasts)
			assert.Contains(t, m.Text, c.nothing)
			assert.NotContains(t, m.Text, "ada@example.com", "no typed text in the email")
			assert.Equal(t, "https://home.example/reset-password#token=the-token", m.Link)
			assert.Equal(t, c.linkText, m.LinkText)
		})
	}
}
