// Package i18n translates the text the server sends to people.
//
// English is the source language and the fallback; French and Spanish ship
// with it. Each language has one catalogue in locales/ (en.toml, fr.toml,
// es.toml), embedded in the binary and loaded once when the package is
// initialised. A catalogue that cannot be read, a template that does not
// parse, or a missing or unexpected catalogue file makes the program fail at
// start, and every test of a package that imports this one fail with it.
//
// # Catalogue format
//
// The catalogues are TOML, the format go-i18n reads natively. One table per
// message, named by its id. The table holds a description (where the text
// appears and which placeholders it offers) and the text: "other" alone, or,
// for a message that depends on a count, one key per plural form of the
// language (English: one, other; French and Spanish: one, many, other).
// Placeholders are Go templates: {{.Date}}, {{.Count}}. A translation may use
// any placeholder its description lists, in any order, and may leave some out.
//
//	[schedule.every.week]
//	description = "..."
//	one = "every week"
//	other = "every {{.Count}} weeks"
//
// # Message ids
//
// Ids are stable identifiers, not English text. Every id is declared once,
// as a MessageID constant in messages.go; code refers to the constant, never
// to a string. To add a text: declare the constant, add the English message
// to locales/en.toml, use the constant. Developers write English only; the
// translator fills fr.toml and es.toml.
//
// # Checks
//
// The tests in catalogue_test.go fail when a catalogue and the code disagree:
// an English id missing from French or Spanish (or missing one of that
// language's plural forms), an id in a catalogue that is not in English, an
// English id with no constant or a constant with no English id, a constant
// no code uses, or a translation using a placeholder its message does not
// offer. To list what the translator still has to do, run from backend/:
//
//	mise exec -- go test ./internal/i18n -run TestCatalogueMissingTranslations
//
// The failure lists, per language, each missing id with the plural forms it
// needs and its English text.
//
// # Fallback
//
// A message missing in a language is rendered in English. A text built from
// several messages (a schedule sentence holding a date and weekday names) is
// built with Compose: if any message it shows is missing, the whole text is
// built again in English, so it never mixes two languages.
//
// # Choosing the language
//
// The language travels in the context: WithLanguage puts it there, Language
// reads it (English when none is set). Middleware sets it from the request's
// Accept-Language header; Match is the same choice for any header value.
// Every tag is reduced to a supported language with Normalize.
package i18n
