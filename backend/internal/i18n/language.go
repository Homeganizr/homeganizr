package i18n

import (
	"context"
	"net/http"
	"sort"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/cases"
	"golang.org/x/text/language"
)

var matcher = language.NewMatcher(supported)

// Normalize reduces any language tag to the supported language that serves
// it best: fr-CA to French, es-MX to Spanish, and anything unrelated, or the
// undefined tag, to English.
func Normalize(tag language.Tag) language.Tag {
	return best(tag)
}

// Bounds on an Accept-Language header, so reading one stays cheap whatever a
// client sends: the part of the header beyond maxAcceptLanguageBytes, and the
// entries beyond maxAcceptLanguageEntries, are ignored.
const (
	maxAcceptLanguageBytes   = 1024
	maxAcceptLanguageEntries = 20
)

// Match picks the language for an Accept-Language header value: the
// supported language that best fits the listed preferences, in their order
// of weight. Each entry is read on its own, so one that cannot be read is
// skipped and the others still count: "fr,xx-YY-abcdefgh" gives French. An
// empty, unreadable or unsupported value gives English.
func Match(acceptLanguage string) language.Tag {
	if len(acceptLanguage) > maxAcceptLanguageBytes {
		acceptLanguage = acceptLanguage[:maxAcceptLanguageBytes]
	}
	entries := strings.Split(acceptLanguage, ",")
	if len(entries) > maxAcceptLanguageEntries {
		entries = entries[:maxAcceptLanguageEntries]
	}
	type weighted struct {
		tag language.Tag
		q   float32
	}
	var prefs []weighted
	for _, entry := range entries {
		tags, qs, err := language.ParseAcceptLanguage(entry)
		if err != nil || len(tags) == 0 {
			continue
		}
		prefs = append(prefs, weighted{tags[0], qs[0]})
	}
	// Highest weight first; entries of equal weight keep their order.
	sort.SliceStable(prefs, func(a, b int) bool { return prefs[a].q > prefs[b].q })
	tags := make([]language.Tag, len(prefs))
	for i, p := range prefs {
		tags[i] = p.tag
	}
	return best(tags...)
}

func best(tags ...language.Tag) language.Tag {
	if len(tags) == 0 {
		return English
	}
	_, i, confidence := matcher.Match(tags...)
	if confidence == language.No {
		return English
	}
	return supported[i]
}

type languageKey struct{}

// WithLanguage returns a context carrying the language, reduced to a
// supported one.
func WithLanguage(ctx context.Context, tag language.Tag) context.Context {
	return context.WithValue(ctx, languageKey{}, Normalize(tag))
}

// Language returns the language the context carries, or English when it
// carries none.
func Language(ctx context.Context) language.Tag {
	if tag, ok := ctx.Value(languageKey{}).(language.Tag); ok {
		return tag
	}
	return English
}

// RenderContext is Render in the context's language.
func RenderContext(ctx context.Context, id MessageID, data Data) string {
	return Render(Language(ctx), id, data)
}

// RenderPluralContext is RenderPlural in the context's language.
func RenderPluralContext(ctx context.Context, id MessageID, count int, data Data) string {
	return RenderPlural(Language(ctx), id, count, data)
}

// Middleware puts the language chosen from the request's Accept-Language
// header in the request context. Answers then depend on that header, so it
// is added to Vary for caches.
func Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Add("Vary", "Accept-Language")
		tag := Match(strings.Join(r.Header.Values("Accept-Language"), ","))
		next.ServeHTTP(w, r.WithContext(WithLanguage(r.Context(), tag)))
	})
}

// Capitalize upper-cases the first letter of a sentence, with the casing
// rules of the language: "lundi et jeudi" becomes "Lundi et jeudi", "écrire"
// becomes "Écrire". Leading punctuation (such as "¿" or "«") is skipped; a
// sentence that starts with a digit is left as it is.
func Capitalize(tag language.Tag, s string) string {
	for i, r := range s {
		switch {
		case unicode.IsLetter(r):
			size := utf8.RuneLen(r)
			return s[:i] + cases.Title(tag).String(s[i:i+size]) + s[i+size:]
		case unicode.IsPunct(r) || unicode.IsSpace(r):
			continue
		default:
			return s
		}
	}
	return s
}
