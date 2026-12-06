package i18n

import (
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"path"
	"slices"
	"strings"
	"text/template"

	goi18n "github.com/nicksnyder/go-i18n/v2/i18n"
	"github.com/pelletier/go-toml/v2"
	"golang.org/x/text/language"
)

// The supported languages. English is the default and the fallback.
var (
	English = language.English
	French  = language.French
	Spanish = language.Spanish
)

// supported lists the languages in matching order: English first, so it is
// the matcher's answer when nothing else fits.
var supported = []language.Tag{English, French, Spanish}

// Supported returns the supported languages, English first.
func Supported() []language.Tag { return slices.Clone(supported) }

//go:embed locales/*.toml
var locales embed.FS

// catalogue is the loaded bundle and one localizer per supported language.
// It is built once, from the embedded files, and never changed afterwards.
type catalogue struct {
	bundle     *goi18n.Bundle
	localizers map[language.Tag]*goi18n.Localizer
}

var loaded = mustLoad(locales)

func mustLoad(fsys fs.FS) *catalogue {
	c, err := load(fsys)
	if err != nil {
		panic("i18n: " + err.Error())
	}
	return c
}

// load reads one catalogue per supported language from fsys. It fails on a
// missing or unexpected file, a file that is not valid TOML or not a
// go-i18n message file, and a message whose text is not a valid template.
func load(fsys fs.FS) (*catalogue, error) {
	bundle := goi18n.NewBundle(English)
	bundle.RegisterUnmarshalFunc("toml", toml.Unmarshal)
	files, err := fs.Glob(fsys, "locales/*")
	if err != nil {
		return nil, err
	}
	want := make(map[string]bool, len(supported))
	for _, tag := range supported {
		want["locales/"+tag.String()+".toml"] = true
	}
	for _, f := range files {
		if !want[f] {
			return nil, fmt.Errorf("unexpected catalogue file %s: catalogues are named after a supported language (%v)", f, supported)
		}
		delete(want, f)
		mf, err := bundle.LoadMessageFileFS(fsys, f)
		if err != nil {
			return nil, fmt.Errorf("catalogue %s: %w", f, err)
		}
		for _, m := range mf.Messages {
			if err := checkTemplates(m); err != nil {
				return nil, fmt.Errorf("catalogue %s: message %q: %w", f, m.ID, err)
			}
		}
	}
	if len(want) > 0 {
		missing := make([]string, 0, len(want))
		for f := range want {
			missing = append(missing, f)
		}
		slices.Sort(missing)
		return nil, fmt.Errorf("missing catalogue files: %s", strings.Join(missing, ", "))
	}
	c := &catalogue{bundle: bundle, localizers: make(map[language.Tag]*goi18n.Localizer, len(supported))}
	for _, tag := range supported {
		c.localizers[tag] = goi18n.NewLocalizer(bundle, tag.String())
	}
	return c, nil
}

// checkTemplates parses every form of a message as the template go-i18n will
// execute, so a broken translation fails at start rather than when shown.
func checkTemplates(m *goi18n.Message) error {
	for form, text := range forms(m) {
		if _, err := template.New(m.ID).Parse(text); err != nil {
			return fmt.Errorf("plural form %s: %w", form, err)
		}
	}
	return nil
}

// forms returns the plural forms a message defines, by CLDR name.
func forms(m *goi18n.Message) map[string]string {
	out := make(map[string]string, 6)
	for form, text := range map[string]string{
		"zero": m.Zero, "one": m.One, "two": m.Two, "few": m.Few, "many": m.Many, "other": m.Other,
	} {
		if text != "" {
			out[form] = text
		}
	}
	return out
}

// Data holds the values of a message's placeholders, by name.
type Data map[string]any

// Render returns the message in the language tag, which is first reduced to
// a supported language. A message the language does not have yet is
// rendered in English. If even that fails (an id with no English text, which
// the catalogue tests forbid), the id itself is returned, so a person sees
// something and the gap is visible.
func Render(tag language.Tag, id MessageID, data Data) string {
	return renderOrID(tag, id, nil, data)
}

// RenderPlural is Render for a message that depends on a count. The count
// chooses the plural form and is offered to the text as {{.Count}}.
func RenderPlural(tag language.Tag, id MessageID, count int, data Data) string {
	return renderOrID(tag, id, count, data)
}

func renderOrID(tag language.Tag, id MessageID, count any, data Data) string {
	s, _ := renderReporting(tag, id, count, data)
	return s
}

// renderReporting is renderOrID that also reports whether the text is in the
// language asked for: false when it fell back to English, or to the id.
func renderReporting(tag language.Tag, id MessageID, count any, data Data) (string, bool) {
	s, inLanguage, err := render(tag, id, count, data)
	if err != nil {
		return string(id), false
	}
	return s, inLanguage
}

// render localizes one message. A message found only in English is not an
// error here: go-i18n reports it as MessageNotFoundErr alongside the English
// text, which is the fallback this package promises; inLanguage is then
// false.
func render(tag language.Tag, id MessageID, count any, data Data) (s string, inLanguage bool, err error) {
	values := make(map[string]any, len(data)+1)
	for k, v := range data {
		values[k] = v
	}
	if count != nil {
		values["Count"] = count
	}
	s, err = loaded.localizers[Normalize(tag)].Localize(&goi18n.LocalizeConfig{
		MessageID:    string(id),
		TemplateData: values,
		PluralCount:  count,
	})
	var notFound *goi18n.MessageNotFoundErr
	if errors.As(err, &notFound) && s != "" {
		return s, false, nil
	}
	if err != nil {
		return "", false, err
	}
	return s, true, nil
}

// List joins items as a list in the language: "Monday and Thursday",
// "Monday, Wednesday and Friday". The words and punctuation between items
// come from the catalogue (ListPair, ListMiddle, ListEnd), so each language
// sets its own conjunction. The items are taken as given: to build a list of
// translated words, use Composer.List, which keeps the whole list in one
// language.
func List(tag language.Tag, items []string) string {
	pieces := make([]fmt.Stringer, len(items))
	for i, item := range items {
		pieces[i] = literal(item)
	}
	return Compose(tag, func(c *Composer) string { return c.List(pieces).String() })
}

// Path of a catalogue in the embedded files, for the tests.
func cataloguePath(tag language.Tag) string { return path.Join("locales", tag.String()+".toml") }
