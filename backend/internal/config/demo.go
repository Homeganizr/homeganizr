package config

import (
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/spf13/pflag"
)

// The kinds of demo server (demo.mode). Empty: a normal server.
const (
	// DemoStore is for one careful visitor at a time, such as the reviewer of
	// an app store: everything works, but no email is sent.
	DemoStore = "store"
	// DemoPublic is open to anyone: what would lock others out, reach other
	// people or publish something is refused.
	DemoPublic = "public"
)

const (
	// MinDemoResetInterval is the shortest demo.reset-interval: a reset signs
	// everybody out.
	MinDemoResetInterval = time.Minute
	// The bounds of a password are those of a member's (service.checkNewPassword).
	minDemoPasswordChars = 10
	maxDemoPasswordChars = 256
)

// DemoConfig makes the server a demo: a household made up by the server, put
// back to how it began at each start and at each interval. Without Mode the
// other settings have no effect.
type DemoConfig struct {
	// Mode is "" (a normal server), DemoStore or DemoPublic.
	Mode string `mapstructure:"mode"`
	// ResetInterval is how long the household is used before it goes back to
	// how it began.
	ResetInterval time.Duration `mapstructure:"reset-interval"`
	// OwnerEmail and MemberEmail, with Password, are how a visitor signs in
	// as the household's owner and as another member.
	OwnerEmail  MaskedString `mapstructure:"owner-email"`
	MemberEmail MaskedString `mapstructure:"member-email"`
	Password    MaskedString `mapstructure:"password"`
}

// On reports whether the server is a demo.
func (c DemoConfig) On() bool { return c.Mode != "" }

// Public reports whether it is a demo open to anyone.
func (c DemoConfig) Public() bool { return c.Mode == DemoPublic }

func (c DemoConfig) validate() error {
	if !c.On() {
		return nil
	}
	var errs []error
	if c.Mode != DemoStore && c.Mode != DemoPublic {
		errs = append(errs, settingError{"demo.mode", "must be store or public, or empty for a normal server"})
	}
	if c.ResetInterval < MinDemoResetInterval {
		errs = append(errs, settingError{"demo.reset-interval", "must be at least one minute"})
	}
	if c.OwnerEmail == "" {
		errs = append(errs, settingError{"demo.owner-email", "is required by demo.mode"})
	}
	if c.MemberEmail == "" {
		errs = append(errs, settingError{"demo.member-email", "is required by demo.mode"})
	}
	if c.OwnerEmail != "" && strings.EqualFold(strings.TrimSpace(string(c.OwnerEmail)), strings.TrimSpace(string(c.MemberEmail))) {
		errs = append(errs, settingError{"demo.member-email", "must be another address than demo.owner-email"})
	}
	if n := utf8.RuneCountInString(string(c.Password)); n < minDemoPasswordChars || n > maxDemoPasswordChars {
		errs = append(errs, settingError{"demo.password", "must have 10 to 256 characters: demo.mode requires it"})
	}
	return errors.Join(errs...)
}

func addDemoFlags(fs *pflag.FlagSet) {
	fs.String("demo.mode", "", "make this server a demo that resets itself: store (everything works) or public (what could disturb other visitors is refused); empty for a normal server")
	fs.Duration("demo.reset-interval", 24*time.Hour, "how often a demo goes back to how it began (also at each start)")
	fs.String("demo.owner-email", "", "email a visitor signs in with as the owner of the demo's household")
	fs.String("demo.member-email", "", "email a visitor signs in with as another member of the demo's household")
	fs.String("demo.password", "", "password of both, 10 to 256 characters; a public demo shows it to every visitor")
}
