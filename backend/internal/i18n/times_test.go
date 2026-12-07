package i18n_test

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// Until a member chooses, the time format follows the language: 12-hour in
// English, 24-hour in French and Spanish; a language the app does not have
// is English.
func TestDefaultTimeFormat(t *testing.T) {
	assert.Equal(t, i18n.H12, i18n.DefaultTimeFormat(i18n.English))
	assert.Equal(t, i18n.H12, i18n.DefaultTimeFormat(language.MustParse("en-GB")))
	assert.Equal(t, i18n.H24, i18n.DefaultTimeFormat(i18n.French))
	assert.Equal(t, i18n.H24, i18n.DefaultTimeFormat(language.MustParse("es-MX")))
	assert.Equal(t, i18n.H12, i18n.DefaultTimeFormat(language.German))
}

func TestTimeOfDay(t *testing.T) {
	for _, c := range []struct {
		hour, minute int
		f            i18n.TimeFormat
		want         string
	}{
		{8, 0, i18n.H12, "8:00 AM"},
		{8, 0, i18n.H24, "08:00"},
		{0, 0, i18n.H12, "12:00 AM"},
		{0, 0, i18n.H24, "00:00"},
		{12, 0, i18n.H12, "12:00 PM"},
		{13, 5, i18n.H12, "1:05 PM"},
		{23, 59, i18n.H24, "23:59"},
		{23, 59, "", "23:59"},
	} {
		assert.Equal(t, c.want, i18n.TimeOfDay(i18n.English, c.hour, c.minute, c.f), "%02d:%02d %s", c.hour, c.minute, c.f)
	}
}
