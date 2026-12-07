package i18n

import (
	"bufio"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"text/template"
	"text/template/parse"

	goi18n "github.com/nicksnyder/go-i18n/v2/i18n"
	"github.com/pelletier/go-toml/v2"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"
)

// The catalogue checks. They read the catalogues with go-i18n's own parser,
// so they see exactly what the program loads.

// extraPlaceholders lists, per message, the placeholders the code offers that
// the English text does not use, so a translation may use them.
var extraPlaceholders = map[MessageID][]string{
	DateLong:           {"DayOrdinal"},
	ScheduleDayOfMonth: {"Day"},
	ScheduleWeekdays:   {"WeekdaysRecurring", "WeekdaysPlural"},
	TimeH24:            {"Hour"},
	TimeH12AM:          {"Hour2"},
	TimeH12PM:          {"Hour2"},
}

// parsed returns every embedded catalogue's messages by id.
func parsed(t *testing.T) map[language.Tag]map[string]*goi18n.Message {
	t.Helper()
	return parseCatalogues(t, locales)
}

// parseCatalogues reads the catalogue of every supported language from
// fsys, which has them under locales/.
func parseCatalogues(t *testing.T, fsys fs.FS) map[language.Tag]map[string]*goi18n.Message {
	t.Helper()
	out := make(map[language.Tag]map[string]*goi18n.Message, len(supported))
	for _, tag := range supported {
		p := cataloguePath(tag)
		buf, err := fs.ReadFile(fsys, p)
		require.NoError(t, err)
		mf, err := goi18n.ParseMessageFileBytes(buf, p, map[string]goi18n.UnmarshalFunc{"toml": toml.Unmarshal})
		require.NoError(t, err, p)
		require.Equal(t, tag, mf.Tag, "%s is read as language %s", p, mf.Tag)
		byID := make(map[string]*goi18n.Message, len(mf.Messages))
		for _, m := range mf.Messages {
			require.NotContains(t, byID, m.ID, "%s defines %q twice", p, m.ID)
			byID[m.ID] = m
		}
		out[tag] = byID
	}
	return out
}

var formOrder = []string{"zero", "one", "two", "few", "many", "other"}

// pluralForms returns the CLDR plural forms go-i18n uses for the language,
// found by asking it which form it picks for a range of counts (go-i18n
// keeps its rules internal).
func pluralForms(t *testing.T, tag language.Tag) []string {
	t.Helper()
	b := goi18n.NewBundle(tag)
	require.NoError(t, b.AddMessages(tag, &goi18n.Message{
		ID: "probe", Zero: "zero", One: "one", Two: "two", Few: "few", Many: "many", Other: "other",
	}))
	l := goi18n.NewLocalizer(b, tag.String())
	seen := map[string]bool{}
	counts := []int{1_000_000, 2_000_000, 10_000_000}
	for n := 0; n <= 1000; n++ {
		counts = append(counts, n)
	}
	for _, n := range counts {
		form, err := l.Localize(&goi18n.LocalizeConfig{MessageID: "probe", PluralCount: n})
		require.NoError(t, err)
		seen[form] = true
	}
	var out []string
	for _, f := range formOrder {
		if seen[f] {
			out = append(out, f)
		}
	}
	return out
}

// isPlural says whether the English message depends on a count.
func isPlural(m *goi18n.Message) bool {
	return m.Zero != "" || m.One != "" || m.Two != "" || m.Few != "" || m.Many != ""
}

// missingTranslations lists, for the translator, what the language lacks of
// what English has: a message, or one of the plural forms the language needs
// for it.
func missingTranslations(t *testing.T, cats map[language.Tag]map[string]*goi18n.Message, tag language.Tag) []string {
	t.Helper()
	en := cats[English]
	plural := pluralForms(t, tag)
	var lines []string
	for _, id := range sortedKeys(en) {
		need := []string{"other"}
		if isPlural(en[id]) {
			need = plural
		}
		m := cats[tag][id]
		var missing []string
		for _, f := range need {
			if m == nil || forms(m)[f] == "" {
				missing = append(missing, f)
			}
		}
		if len(missing) == 0 {
			continue
		}
		what := "missing"
		if m != nil {
			what = "missing plural forms " + strings.Join(missing, ", ")
		}
		lines = append(lines, fmt.Sprintf("  [%s]  %s; needs %s; English: %q",
			id, what, strings.Join(need, ", "), en[id].Other))
	}
	return lines
}

// TestCatalogueMissingTranslations fails while a language lacks a message
// English has, or one of the plural forms the language needs for it. Its
// output is the translator's to-do list.
func TestCatalogueMissingTranslations(t *testing.T) {
	cats := parsed(t)
	for _, tag := range supported {
		t.Run(tag.String(), func(t *testing.T) {
			if lines := missingTranslations(t, cats, tag); len(lines) > 0 {
				t.Errorf("%s (%s): %d of %d messages to translate:\n%s",
					cataloguePath(tag), tag, len(lines), len(cats[English]), strings.Join(lines, "\n"))
			}
		})
	}
}

// extraIDs lists the ids the language has that English does not.
func extraIDs(cats map[language.Tag]map[string]*goi18n.Message, tag language.Tag) []string {
	var extra []string
	for _, id := range sortedKeys(cats[tag]) {
		if cats[English][id] == nil {
			extra = append(extra, id)
		}
	}
	return extra
}

// TestCatalogueNoExtraIDs: a translation may hold only ids English has.
func TestCatalogueNoExtraIDs(t *testing.T) {
	cats := parsed(t)
	for _, tag := range supported[1:] {
		assert.Empty(t, extraIDs(cats, tag), "%s has ids that are not in English: remove them", cataloguePath(tag))
	}
}

// unknownForms lists the plural forms a language uses that it cannot: not
// its own, or on a message that does not depend on a count.
func unknownForms(t *testing.T, cats map[language.Tag]map[string]*goi18n.Message, tag language.Tag) []string {
	t.Helper()
	plural := pluralForms(t, tag)
	var out []string
	for _, id := range sortedKeys(cats[tag]) {
		en := cats[English][id]
		allowed := []string{"other"}
		if en != nil && isPlural(en) {
			allowed = plural
		}
		for _, f := range sortedKeys(forms(cats[tag][id])) {
			if !slices.Contains(allowed, f) {
				out = append(out, fmt.Sprintf("%s: message %q has a plural form %q it cannot use", cataloguePath(tag), id, f))
			}
		}
	}
	return out
}

// TestCatalogueNoUnknownForms: a translation uses only the plural forms of
// its language, and only on messages that depend on a count.
func TestCatalogueNoUnknownForms(t *testing.T) {
	cats := parsed(t)
	for _, tag := range supported {
		assert.Empty(t, unknownForms(t, cats, tag))
	}
}

// misusedPlaceholders lists the placeholders a translation uses that the
// code does not offer to its message (so it would render "<no value>").
// extra names, per message, the placeholders the code offers that the English
// text does not use.
func misusedPlaceholders(t *testing.T, cats map[language.Tag]map[string]*goi18n.Message, extra map[MessageID][]string) []string {
	t.Helper()
	var out []string
	for _, id := range sortedKeys(cats[English]) {
		en := cats[English][id]
		allowed := map[string]bool{}
		for _, text := range forms(en) {
			for _, f := range fields(t, text) {
				allowed[f] = true
			}
		}
		for _, f := range extra[MessageID(id)] {
			allowed[f] = true
		}
		if isPlural(en) {
			allowed["Count"] = true
		}
		for _, tag := range supported[1:] {
			m := cats[tag][id]
			if m == nil {
				continue
			}
			for _, form := range sortedKeys(forms(m)) {
				for _, f := range fields(t, forms(m)[form]) {
					if !allowed[f] {
						out = append(out, fmt.Sprintf("%s: message %q (%s) uses {{.%s}}, which it is not given; it may use %v",
							cataloguePath(tag), id, form, f, sortedKeys(allowed)))
					}
				}
			}
		}
	}
	for id := range extra {
		if cats[English][string(id)] == nil {
			out = append(out, fmt.Sprintf("extraPlaceholders names %q, which English does not have", id))
		}
	}
	slices.Sort(out)
	return out
}

// TestCataloguePlaceholders: a translation uses only the placeholders the
// code offers to its message, so none renders as "<no value>".
func TestCataloguePlaceholders(t *testing.T) {
	assert.Empty(t, misusedPlaceholders(t, parsed(t), extraPlaceholders))
}

// brokenCatalogues is a tiny set of catalogues that break every rule above.
func brokenCatalogues(t *testing.T) map[language.Tag]map[string]*goi18n.Message {
	t.Helper()
	return parseCatalogues(t, fstest.MapFS{
		"locales/en.toml": {Data: []byte(`
[greeting]
other = "Hello {{.Name}}."

[things]
one = "One thing."
other = "{{.Count}} things."

[only_english]
other = "Only here."
`)},
		"locales/fr.toml": {Data: []byte(`
[greeting]
other = "Bonjour {{.Name}} {{.Surname}}."

[things]
one = "Une chose."
many = "Beaucoup de choses."
few = "Quelques choses."
other = "{{.Count}} choses."

[unknown_to_english]
other = "Inconnu."
`)},
		"locales/es.toml": {Data: []byte(`
[greeting]
one = "Hola."
other = "Hola {{.Name}}."
`)},
	})
}

// The checks fail on catalogues that are wrong: a check that found nothing
// in any catalogue would pass whatever the files held.
func TestCatalogueChecksCatchBrokenCatalogues(t *testing.T) {
	cats := brokenCatalogues(t)

	assert.Equal(t, []string{"unknown_to_english"}, extraIDs(cats, French))
	assert.Empty(t, extraIDs(cats, Spanish))

	missingFr := strings.Join(missingTranslations(t, cats, French), "\n")
	assert.Contains(t, missingFr, "[only_english]  missing;")
	assert.NotContains(t, missingFr, "[greeting]")
	missingEs := strings.Join(missingTranslations(t, cats, Spanish), "\n")
	assert.Contains(t, missingEs, "[only_english]  missing;")
	assert.Contains(t, missingEs, "[things]  missing;", "no Spanish message at all")

	assert.Equal(t, []string{`locales/es.toml: message "greeting" has a plural form "one" it cannot use`}, unknownForms(t, cats, Spanish))
	assert.Equal(t, []string{`locales/fr.toml: message "things" has a plural form "few" it cannot use`}, unknownForms(t, cats, French))
	assert.Empty(t, unknownForms(t, cats, English))

	problems := misusedPlaceholders(t, cats, map[MessageID][]string{"nowhere": {"X"}})
	require.Len(t, problems, 2)
	assert.Contains(t, problems[0], `extraPlaceholders names "nowhere"`)
	assert.Contains(t, problems[1], `locales/fr.toml: message "greeting" (other) uses {{.Surname}}`)
	assert.Empty(t, misusedPlaceholders(t, cats, map[MessageID][]string{"greeting": {"Surname"}}), "an offered placeholder is allowed")
}

// fields finds placeholders, including inside conditionals and ranges.
func TestFieldsFindsPlaceholders(t *testing.T) {
	assert.Equal(t, []string{"Name"}, fields(t, "Hi {{.Name}}."))
	assert.ElementsMatch(t, []string{"A", "B", "C"}, fields(t, "{{if .A}}{{.B}}{{else}}{{.C}}{{end}}"))
	assert.Empty(t, fields(t, "No placeholder."))
}

// fields returns the placeholders ({{.Name}}) a template uses.
func fields(t *testing.T, text string) []string {
	t.Helper()
	tpl, err := template.New("").Parse(text)
	require.NoError(t, err, text)
	var out []string
	var walk func(n parse.Node)
	walk = func(n parse.Node) {
		switch n := n.(type) {
		case *parse.ListNode:
			if n == nil {
				return
			}
			for _, c := range n.Nodes {
				walk(c)
			}
		case *parse.ActionNode:
			walk(n.Pipe)
		case *parse.PipeNode:
			if n == nil {
				return
			}
			for _, c := range n.Cmds {
				walk(c)
			}
		case *parse.CommandNode:
			for _, a := range n.Args {
				walk(a)
			}
		case *parse.FieldNode:
			out = append(out, n.Ident[0])
		case *parse.IfNode:
			walk(n.Pipe)
			walk(n.List)
			walk(n.ElseList)
		case *parse.RangeNode:
			walk(n.Pipe)
			walk(n.List)
			walk(n.ElseList)
		case *parse.WithNode:
			walk(n.Pipe)
			walk(n.List)
			walk(n.ElseList)
		}
	}
	if tpl.Tree != nil {
		walk(tpl.Root)
	}
	return out
}

// constants returns the MessageID constants declared in messages.go, by name.
func constants(t *testing.T) map[string]MessageID {
	t.Helper()
	f, err := parser.ParseFile(token.NewFileSet(), "messages.go", nil, 0)
	require.NoError(t, err)
	out := map[string]MessageID{}
	for _, d := range f.Decls {
		gd, ok := d.(*ast.GenDecl)
		if !ok || gd.Tok != token.CONST {
			continue
		}
		for _, spec := range gd.Specs {
			vs := spec.(*ast.ValueSpec)
			typ, ok := vs.Type.(*ast.Ident)
			require.True(t, ok && typ.Name == "MessageID", "messages.go: constant %s must be declared with type MessageID", vs.Names[0].Name)
			require.Len(t, vs.Values, len(vs.Names))
			for i, name := range vs.Names {
				lit, ok := vs.Values[i].(*ast.BasicLit)
				require.True(t, ok && lit.Kind == token.STRING, "messages.go: constant %s must be a string literal", name.Name)
				v, err := strconv.Unquote(lit.Value)
				require.NoError(t, err)
				out[name.Name] = MessageID(v)
			}
		}
	}
	return out
}

// TestCatalogueMatchesConstants: every English id is declared as a constant,
// once, and every constant has an English message.
func TestCatalogueMatchesConstants(t *testing.T) {
	en := parsed(t)[English]
	consts := constants(t)
	byID := map[MessageID]string{}
	for name, id := range consts {
		if other, ok := byID[id]; ok {
			t.Errorf("constants %s and %s share the id %q", name, other, id)
		}
		byID[id] = name
		if en[string(id)] == nil {
			t.Errorf("constant %s: id %q is not in %s", name, id, cataloguePath(English))
		}
	}
	for _, id := range sortedKeys(en) {
		if _, ok := byID[MessageID(id)]; !ok {
			t.Errorf("%s: id %q has no constant in messages.go", cataloguePath(English), id)
		}
	}
}

// TestMessageConstantsUsed: every constant is used by Go code outside
// messages.go and outside tests.
func TestMessageConstantsUsed(t *testing.T) {
	consts := constants(t)
	used := references(t)
	for name, id := range consts {
		assert.True(t, used[name], "constant %s (%q) is not used by any code: use it or remove it and its messages", name, id)
	}
}

// references returns the names of this package's identifiers used by the
// module's Go code, tests excluded: plain names inside this package (other
// than messages.go), qualified names (i18n.X) elsewhere.
func references(t *testing.T) map[string]bool {
	t.Helper()
	root, err := filepath.Abs(filepath.Join("..", ".."))
	require.NoError(t, err)
	module := modulePath(t, filepath.Join(root, "go.mod"))
	here, err := filepath.Abs(".")
	require.NoError(t, err)
	importPath := module + "/internal/i18n"

	used := map[string]bool{}
	fset := token.NewFileSet()
	err = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			name := d.Name()
			if path != root && (strings.HasPrefix(name, ".") || name == "testdata" || name == "node_modules" || name == "vendor") {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return nil
		}
		dir := filepath.Dir(path)
		if dir == here && filepath.Base(path) == "messages.go" {
			return nil
		}
		f, err := parser.ParseFile(fset, path, nil, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		if dir == here {
			ast.Inspect(f, func(n ast.Node) bool {
				if id, ok := n.(*ast.Ident); ok {
					used[id.Name] = true
				}
				return true
			})
			return nil
		}
		local := ""
		for _, imp := range f.Imports {
			if p, _ := strconv.Unquote(imp.Path.Value); p == importPath {
				local = "i18n"
				if imp.Name != nil {
					local = imp.Name.Name
				}
			}
		}
		if local == "" {
			return nil
		}
		ast.Inspect(f, func(n ast.Node) bool {
			if sel, ok := n.(*ast.SelectorExpr); ok {
				if x, ok := sel.X.(*ast.Ident); ok && x.Name == local {
					used[sel.Sel.Name] = true
				}
			}
			return true
		})
		return nil
	})
	require.NoError(t, err)
	return used
}

func modulePath(t *testing.T, goMod string) string {
	t.Helper()
	f, err := os.Open(goMod)
	require.NoError(t, err)
	defer func() { _ = f.Close() }()
	s := bufio.NewScanner(f)
	for s.Scan() {
		if rest, ok := strings.CutPrefix(strings.TrimSpace(s.Text()), "module "); ok {
			return strings.TrimSpace(rest)
		}
	}
	t.Fatalf("%s has no module line", goMod)
	return ""
}

func sortedKeys[V any](m map[string]V) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	return keys
}
