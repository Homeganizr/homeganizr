package i18n

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"
)

func TestMatch(t *testing.T) {
	tests := map[string]language.Tag{
		"":                         English,
		"fr":                       French,
		"fr-CA":                    French,
		"fr-FR,fr;q=0.9,en;q=0.8":  French,
		"es-MX":                    Spanish,
		"es-419":                   Spanish,
		"en-GB":                    English,
		"de":                       English,
		"de, es;q=0.5":             Spanish,
		"de;q=0.9, fr;q=0.5":       French,
		"en;q=0.2, fr;q=0.9":       French,
		"fr;q=0, es":               Spanish,
		"*":                        English,
		"ja-JP":                    English,
		"not a language at all!!!": English,
		";;;,,,":                   English,
		// One unreadable entry does not discard the others.
		"fr,xx-YY-abcdefgh":                  French,
		"fr, zz-ZZZZZ":                       French,
		"fr, 123":                            French,
		"fr;q=abc, es":                       Spanish,
		"xx-YY-abcdefgh, es":                 Spanish,
		"fr;q=0.3, xx-YY-abcdefgh, es;q=0.8": Spanish,
	}
	for header, want := range tests {
		assert.Equal(t, want, Match(header), "Accept-Language %q", header)
	}
}

// A header is read within bounds: entries and bytes past them are ignored.
func TestMatchBounds(t *testing.T) {
	filler := strings.Repeat("de,", maxAcceptLanguageEntries)
	assert.Equal(t, English, Match(filler+"fr"), "entries past the limit are ignored")
	assert.Equal(t, French, Match(strings.Repeat("de,", maxAcceptLanguageEntries-1)+"fr"))
	assert.Equal(t, English, Match(strings.Repeat(" ", maxAcceptLanguageBytes)+"fr"), "bytes past the limit are ignored")
	assert.Equal(t, English, Match(strings.Repeat("x", 100000)))
}

func TestNormalize(t *testing.T) {
	assert.Equal(t, French, Normalize(language.MustParse("fr-BE")))
	assert.Equal(t, Spanish, Normalize(language.MustParse("es-AR")))
	assert.Equal(t, English, Normalize(language.MustParse("en-AU")))
	assert.Equal(t, English, Normalize(language.German))
	assert.Equal(t, English, Normalize(language.Und))
	assert.Equal(t, []language.Tag{English, French, Spanish}, Supported())
}

func TestLanguageInContext(t *testing.T) {
	ctx := t.Context()
	assert.Equal(t, English, Language(ctx), "no language set")
	assert.Equal(t, French, Language(WithLanguage(ctx, language.MustParse("fr-CA"))))
	assert.Equal(t, English, Language(WithLanguage(ctx, language.Japanese)), "reduced to a supported language")
	type otherKey struct{}
	assert.Equal(t, English, Language(context.WithValue(ctx, otherKey{}, French)), "another key is not a language")
}

func TestMiddleware(t *testing.T) {
	var got language.Tag
	h := Middleware(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
		got = Language(r.Context())
	}))
	for header, want := range map[string]language.Tag{"": English, "es-ES,es;q=0.9": Spanish, "it": English} {
		r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
		if header != "" {
			r.Header.Set("Accept-Language", header)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		assert.Equal(t, want, got, "Accept-Language %q", header)
		assert.Equal(t, "Accept-Language", w.Header().Get("Vary"))
	}

	// Several header lines are read as one list.
	r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
	r.Header.Add("Accept-Language", "de")
	r.Header.Add("Accept-Language", "fr;q=0.5")
	h.ServeHTTP(httptest.NewRecorder(), r)
	assert.Equal(t, French, got)
}

func TestCapitalize(t *testing.T) {
	tests := []struct{ in, want string }{
		{"lundi et jeudi, chaque semaine.", "Lundi et jeudi, chaque semaine."},
		{"écrire", "Écrire"},
		{"miércoles y sábado", "Miércoles y sábado"},
		{"ǆungla", "ǅungla"}, // a digraph takes its title case, not its upper case
		{"¿qué?", "¿Qué?"},
		{"« été »", "« Été »"},
		{"Already", "Already"},
		{"15 du mois", "15 du mois"},
		{"", ""},
		{"...", "..."},
	}
	for _, tt := range tests {
		assert.Equal(t, tt.want, Capitalize(French, tt.in), tt.in)
	}
	assert.Equal(t, "İstanbul", Capitalize(language.Turkish, "istanbul"), "the language's casing rules")
}

func TestRender(t *testing.T) {
	assert.Equal(t, "Once, on Saturday.", Render(English, ScheduleOnceOn, Data{"Date": "Saturday"}))
	assert.Equal(t, "Once, on Saturday.", Render(language.German, ScheduleOnceOn, Data{"Date": "Saturday"}), "unsupported language: English")
	assert.Equal(t, "Once, on Saturday.", RenderContext(t.Context(), ScheduleOnceOn, Data{"Date": "Saturday"}))
	assert.Equal(t, "no.such.message", Render(English, MessageID("no.such.message"), nil), "an unknown id shows itself")
	assert.Equal(t, "Monday", WeekdayName(English, 1))
	assert.Equal(t, "December", MonthName(English, 12))
	assert.Equal(t, "31st", DayOrdinal(English, 31))
}

// TestRenderPlural checks the mechanism with the test fixture, not the real
// French and Spanish catalogues, which the translator changes.
func TestRenderPlural(t *testing.T) {
	UseCatalogues(t, os.DirFS("testdata/fixture"), "fr.toml", "es.toml")
	assert.Equal(t, "Every week, counted from the day it was last done.", RenderPlural(English, ScheduleAfterCompletionWeek, 1, nil))
	assert.Equal(t, "Every 2 weeks, counted from the day it was last done.", RenderPlural(English, ScheduleAfterCompletionWeek, 2, nil))
	assert.Equal(t, "Every 0 weeks, counted from the day it was last done.", RenderPlural(English, ScheduleAfterCompletionWeek, 0, nil),
		"English: 0 takes the other form")

	// Each language's plural rules choose the form.
	assert.Equal(t, "Chaque mois, à compter de la dernière fois.", RenderPlural(French, ScheduleAfterCompletionMonth, 1, nil))
	assert.Equal(t, "Tous les 2 mois, à compter de la dernière fois.", RenderPlural(French, ScheduleAfterCompletionMonth, 2, nil))
	assert.Equal(t, "Tous les 1000000 mois, à compter de la dernière fois.", RenderPlural(French, ScheduleAfterCompletionMonth, 1_000_000, nil),
		"French 'many'")
	assert.Equal(t, "Cada mes, contando desde la última vez.", RenderPluralContext(WithLanguage(t.Context(), Spanish), ScheduleAfterCompletionMonth, 1, nil))
	assert.Equal(t, "Cada 12 meses, contando desde la última vez.", RenderPlural(Spanish, ScheduleAfterCompletionMonth, 12, nil))

	// A message the language does not have yet falls back to English.
	assert.Equal(t, "Every 999 weeks, counted from the day it was last done.",
		RenderPluralContext(WithLanguage(t.Context(), French), ScheduleAfterCompletionWeek, 999, nil), "not in the French fixture: English")

	// The count is offered as {{.Count}} even with other data.
	assert.Equal(t, "Every 3 days, counted from the day it was last done.", RenderPlural(English, ScheduleAfterCompletionDay, 3, Data{"Unused": 1}))
}

func TestList(t *testing.T) {
	assert.Empty(t, List(English, nil))
	assert.Equal(t, "Monday", List(English, []string{"Monday"}))
	assert.Equal(t, "Monday and Friday", List(English, []string{"Monday", "Friday"}))
	assert.Equal(t, "Monday, Tuesday and Friday", List(English, []string{"Monday", "Tuesday", "Friday"}))
	assert.Equal(t, "A, B, C and D", List(English, []string{"A", "B", "C", "D"}))
}

func TestLoadRefusesBrokenCatalogues(t *testing.T) {
	good := func() fstest.MapFS {
		return fstest.MapFS{
			"locales/en.toml": {Data: []byte("[a.b]\nother = \"A {{.X}}\"\n")},
			"locales/fr.toml": {Data: []byte("")},
			"locales/es.toml": {Data: []byte("# nothing yet\n")},
		}
	}
	_, err := load(good())
	require.NoError(t, err)

	tests := map[string]func(fstest.MapFS){
		"missing file":    func(f fstest.MapFS) { delete(f, "locales/es.toml") },
		"unexpected file": func(f fstest.MapFS) { f["locales/de.toml"] = &fstest.MapFile{Data: nil} },
		"not toml":        func(f fstest.MapFS) { f["locales/fr.toml"] = &fstest.MapFile{Data: []byte("[a.b\nother=")} },
		"bad template": func(f fstest.MapFS) {
			f["locales/fr.toml"] = &fstest.MapFile{Data: []byte("[a.b]\nother = \"{{.X\"\n")}
		},
		"bad plural form": func(f fstest.MapFS) {
			f["locales/fr.toml"] = &fstest.MapFile{Data: []byte("[a.b]\none = \"un\"\nother = \"{{if}}\"\n")}
		},
		"mixed keys": func(f fstest.MapFS) {
			f["locales/fr.toml"] = &fstest.MapFile{Data: []byte("[a]\nother = \"x\"\n[a.b]\nother = \"y\"\n")}
		},
	}
	for name, breakIt := range tests {
		f := good()
		breakIt(f)
		_, err := load(f)
		assert.Error(t, err, name)
	}
}

// TestEmbeddedCataloguesLoad: the real catalogues load (the package would
// not have initialised otherwise) and English holds every message.
func TestEmbeddedCataloguesLoad(t *testing.T) {
	c, err := load(locales)
	require.NoError(t, err)
	assert.ElementsMatch(t, supported, c.bundle.LanguageTags())
}
