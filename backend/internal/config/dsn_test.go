package config_test

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

const pw = "s3cretmarker"

// The password never appears in a printed DSN, whatever the string: an
// unusual character in the password, a missing scheme, the key=value form,
// or anything that does not parse. What cannot be parsed with confidence is
// the fixed placeholder, never part of the input.
func TestDSNNeverPrintsThePassword(t *testing.T) {
	for _, tc := range []struct{ raw, want string }{
		{"postgres://u:" + pw + "@db:5432/app?sslmode=require", "postgres://db:5432/app?sslmode=require"},
		{"postgres://u:5432/" + pw + "@127.0.0.1:1/db", config.HiddenDSN},
		{"postgres://u:1234#" + pw + "@127.0.0.1:1/db", config.HiddenDSN},
		{"postgres://u:12?" + pw + "@127.0.0.1:1/db", config.HiddenDSN},
		{"postgres://h/db?password=sec@" + pw, "postgres://h/db?password=redacted"},
		{"postgres://u@h/db?sslpassword=abc@" + pw, "postgres://h/db?sslpassword=redacted"},
		{"redis://h:6379/0?password=a@" + pw, "redis://h:6379/0?password=redacted"},
		{"postgres://u:" + pw + "@h/db?application_name=me@home", "postgres://h/db?application_name=redacted"},
		{"postgres://u:" + pw + "@h/db?application_name=homeganizr&connect_timeout=5", "postgres://h/db?application_name=homeganizr&connect_timeout=5"},
		{"postgres://u:a@" + pw + "@127.0.0.1:1/db", "postgres://127.0.0.1:1/db"},
		{"postgres://u:" + pw + "@h1:5432,h2:5433/app", "postgres://h1:5432,h2:5433/app"},
		{"postgres://u:" + pw + "@[::1]:5432/app", "postgres://[::1]:5432/app"},
		{"postgres://u:" + pw + "@db/app?password=" + pw + "&sslmode=disable", "postgres://db/app?password=redacted&sslmode=disable"},
		{"redis://:" + pw + "@cache:6379/0", "redis://cache:6379/0"},
		{"postgres://db/app", "postgres://db/app"},
		{"postgres://u:00000?host=/tmp@/app", config.HiddenDSN},
		{"postgres://u:12345?sslmode=prefer@db/app", config.HiddenDSN},
		{"postgres://0000A?host=@/app?host=x", config.HiddenDSN},
		{"postgres://u:pw@db/app?&", "postgres://db/app"},
		{"postgres:///app?host=/var/run/postgresql", "postgres:///app?host=redacted"},
		{"postgres://u:" + pw + "@/app?host=/tmp", "postgres:///app?host=redacted"},
		{"POSTGRES://u:" + pw + "@db/app", "postgres://db/app"},
		{"postgres://db/app?channel_binding=require&gssencmode=disable&load_balance_hosts=random", "postgres://db/app?channel_binding=require&gssencmode=disable&load_balance_hosts=random"},
		{"postgres://u:" + pw + "@db/app?sslmode=disable&&connect_timeout=5&", "postgres://db/app?connect_timeout=5&sslmode=disable"},
		{"postgres://h/db?password=ab&" + pw + "=x", config.HiddenDSN},
		{"postgres://h/db?search_path=app&sslmode=disable", "postgres://h/db?search_path=redacted&sslmode=disable"},
		{"u:" + pw + "@db:5432/app", config.HiddenDSN},
		{"//u:" + pw + "@db/app", config.HiddenDSN},
		{"host=db user=u password=" + pw, config.HiddenDSN},
		{"host=db password='" + pw + " x' user=u", config.HiddenDSN},
		{"postgres://u:" + pw + "@[::1/app", config.HiddenDSN},
		{"postgres://u:" + pw + "@db:port/app", config.HiddenDSN},
		{"postgres://u:" + pw, config.HiddenDSN},
		{"postgres://u:" + pw + "@db/app#" + pw, config.HiddenDSN},
		{"postgres://u:" + pw + "@db/app\n" + pw, config.HiddenDSN},
		{"postgres://u:" + pw + "@db/a pp", config.HiddenDSN},
		{"postgres://u:" + pw + "@db/app?" + pw, config.HiddenDSN},
	} {
		d := config.DSN(tc.raw)
		assert.Equal(t, tc.want, d.String(), tc.raw)
		p := &d
		holder := struct {
			D config.DSN
			P *config.DSN
		}{d, p}
		cfg := config.Config{DatabaseURL: d, ValkeyURL: d}
		for _, out := range []string{
			d.String(), d.LogValue().String(),
			fmt.Sprintf("%v %s %q %+v %#v %x %X %10s %-10v", d, d, d, d, d, d, d, d, d),
			fmt.Sprintf("%v %s %q %+v %#v %x", p, p, p, p, p, p),
			fmt.Sprintf("%v %+v %#v", holder, holder, holder),
			fmt.Sprintf("%v %+v %#v", cfg, cfg, cfg),
			fmt.Sprintf("%v %+v %#v", &cfg, &cfg, &cfg),
		} {
			assert.NotContains(t, out, pw, tc.raw)
			assert.NotContains(t, out, fmt.Sprintf("%x", pw), tc.raw)
		}
		b, err := json.Marshal(struct{ D config.DSN }{d})
		assert.NoError(t, err)
		assert.NotContains(t, string(b), pw, tc.raw)
	}
	assert.Empty(t, config.DSN("").String())
}

// A marker placed in the password position never appears in the output,
// whatever surrounds it.
func FuzzDSNHidesThePassword(f *testing.F) {
	for _, s := range []string{"5432/", "1234#", "a@b", "?x", "", "%", "[", "]:", "/@", " ", "\n", "1?sslmode=", "&sslmode=", "?application_name=", "00000?host=/tmp", "12345?sslmode=prefer"} {
		f.Add("postgres", "u", s, "db:5432/app?sslmode=require")
	}
	f.Fuzz(func(t *testing.T, scheme, user, around, rest string) {
		const marker = "zqxjmarkerzqxj"
		for _, raw := range []string{
			scheme + "://" + user + ":" + around + marker + around + "@" + rest,
			scheme + "://" + user + ":" + marker + around + "@" + rest,
			"host=h password=" + around + marker + around + " " + rest,
			// In a query value, legitimately holding an @.
			scheme + "://" + user + "@" + rest + "?password=" + around + marker + around,
			scheme + "://" + rest + "?sslpassword=a@" + marker + around,
		} {
			if strings.Contains(scheme+user+rest, marker) {
				t.Skip()
			}
			if out := config.DSN(raw).String(); strings.Contains(out, marker) {
				t.Fatalf("%q printed as %q", raw, out)
			}
		}
	})
}

// A URL that cannot be split as meant is refused at start-up, by a message
// that says what is refused and never quotes the value: a fragment, an @ in
// the database path, a query parameter without a value. That is what a /,
// # or ? left unescaped in a password produces. An @ in the user info or in
// a query value is legitimate. The check covers every DSN field.
func TestAnAmbiguousURLIsRefused(t *testing.T) {
	for _, tc := range []struct{ raw, says string }{
		{"postgres://u:5432/" + pw + "@127.0.0.1:1/db", "an @ in the database path"},
		{"postgres://u:1234#" + pw + "@127.0.0.1:1/db", "a # (fragment)"},
		{"postgres://u:12?" + pw + "@127.0.0.1:1/db", "an @ in the query of an address with no database path"},
		{"postgres://u:p@db/app?" + pw, "a query parameter without ="},
		{"postgres://u:00000?host=/tmp@/app", "an @ in the query of an address with no database path"},
		{"postgres://u:12345?sslmode=prefer@db/app", "an @ in the query of an address with no database path"},
	} {
		clearEnv(t)
		t.Setenv("HOMEGANIZR_DATABASE_URL", tc.raw)
		_, err := config.Load(newFlags(t))
		if assert.Error(t, err, tc.raw) {
			assert.Contains(t, err.Error(), "database-url")
			assert.Contains(t, err.Error(), tc.says)
			assert.NotContains(t, err.Error(), pw)
		}
	}
	for _, raw := range []string{
		"postgres://u:a%2Fb@db:5432/app?sslmode=disable",
		"postgres://u:a@b@db/app",
		"postgres://u:pw@h/db?application_name=me@home",
		"postgres:///db?host=/var/run/postgresql&user=u@tenant",
		"postgres://u:pw@h/db?sslrootcert=/etc/ca@2024.pem",
		"host=db user=u password=x",
		"postgres://u:p@db/app?sslmode=disable&",
		"postgres://u:p@db/app?sslmode=disable&&connect_timeout=5",
	} {
		clearEnv(t)
		t.Setenv("HOMEGANIZR_DATABASE_URL", raw)
		_, err := config.Load(newFlags(t))
		assert.NoError(t, err, raw)
	}
	clearEnv(t)
	t.Setenv("HOMEGANIZR_DATABASE_URL", "postgres://db/app")
	t.Setenv("HOMEGANIZR_VALKEY_URL", "redis://:5/"+pw+"@cache:6379/0")
	_, err := config.Load(newFlags(t))
	if assert.Error(t, err) {
		assert.Contains(t, err.Error(), "valkey-url")
		assert.NotContains(t, err.Error(), pw)
	}
}
