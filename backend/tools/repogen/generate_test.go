package main

import (
	"flag"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/tools/go/packages"
)

var update = flag.Bool("update", false, "rewrite the golden files")

const importRoot = "github.com/homeganizr/homeganizr/backend/tools/repogen/testdata/"

func rel(t *testing.T, base, path string) string {
	t.Helper()
	r, err := filepath.Rel(base, path)
	require.NoError(t, err)
	return filepath.ToSlash(r)
}

func TestGolden(t *testing.T) {
	dir, err := filepath.Abs("testdata/ok/internal")
	require.NoError(t, err)
	res, err := Generate(dir)
	require.NoError(t, err)

	got := map[string]string{}
	for p, b := range res.Files {
		got[rel(t, dir, p)] = string(b)
	}
	golden, err := filepath.Abs("testdata/golden")
	require.NoError(t, err)
	if *update {
		for name, content := range got {
			path := filepath.Join(golden, filepath.FromSlash(name)+".golden")
			require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
			require.NoError(t, os.WriteFile(path, []byte(content), 0o644))
		}
	}
	want := map[string]string{}
	require.NoError(t, filepath.WalkDir(golden, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		b, err := os.ReadFile(p)
		want[strings.TrimSuffix(rel(t, golden, p), ".golden")] = string(b)
		return err
	}))
	assert.Equal(t, want, got)

	// A removed method and a removed interface drop their generated code;
	// files not written by repogen are left alone.
	var removed []string
	for _, p := range res.Remove {
		removed = append(removed, rel(t, dir, p))
	}
	assert.Equal(t, []string{"postgres/orphan_gen.go"}, removed)
	assert.NotContains(t, got["postgres/widget_gen.go"], "Gone")
	assert.NotContains(t, got["cache/widget_gen.go"], "Gone")

	// The hand-written methods are skipped, the rest stubbed.
	assert.Equal(t, []string{
		"postgres.NoteRepository.Read",
		"postgres.WidgetRepository.Get",
		"postgres.WidgetRepository.Link",
		"postgres.WidgetRepository.List",
		"postgres.WidgetRepository.Save",
		"postgres.WidgetRepository.Shadow",
	}, res.Stubs)
	assert.NotContains(t, got["postgres/note_gen.go"], ") Ping(")
	assert.NotContains(t, got["cache/note_gen.go"], ") Read(")
	assert.Contains(t, got["cache/note_gen.go"], ") Ping(")
}

func TestIdempotent(t *testing.T) {
	dir := copyFixture(t, "ok")
	res, err := Generate(dir)
	require.NoError(t, err)
	_, err = res.Apply()
	require.NoError(t, err)

	again, err := Generate(dir)
	require.NoError(t, err)
	changed, err := again.Apply()
	require.NoError(t, err)
	assert.Empty(t, changed)
	assert.Empty(t, again.Remove)
}

// TestOutputCompiles generates into a copy of the fixture and type-checks the
// result, hand-written and generated code together.
func TestOutputCompiles(t *testing.T) {
	dir := copyFixture(t, "ok")
	res, err := Generate(dir)
	require.NoError(t, err)
	_, err = res.Apply()
	require.NoError(t, err)

	pkgs, err := packages.Load(&packages.Config{
		Mode: packages.NeedName | packages.NeedTypes | packages.NeedSyntax | packages.NeedTypesInfo |
			packages.NeedImports | packages.NeedDeps,
		Dir: dir,
	}, "./...")
	require.NoError(t, err)
	require.Len(t, pkgs, 6)
	for _, p := range pkgs {
		assert.Empty(t, p.Errors, p.PkgPath)
	}
}

func TestErrors(t *testing.T) {
	const repoHead = "package repository\n\nimport \"context\"\n\nvar _ context.Context\n\n"
	const pg = "package postgres\n\nimport \"context\"\n\ntype XRepository struct{}\n"
	const ca = "package cache\n\nimport (\n\t\"context\"\n\n\t\"{{ROOT}}/repository\"\n)\n\ntype XRepository struct{ next repository.XRepository }\n"
	cases := []struct {
		name  string
		files map[string]string
		want  string
	}{
		{"signature mismatch", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context, id string) error }\n",
			"postgres/p.go":   pg + "func (*XRepository) Get(ctx context.Context, id int) error { return nil }\n",
			"cache/c.go":      ca,
		}, "hand-written method postgres.XRepository.Get has signature"},
		{"method not in interface", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context) error }\n",
			"postgres/p.go":   pg,
			"cache/c.go":      ca + "func (c *XRepository) Old(ctx context.Context) error { return nil }\n",
		}, "hand-written method cache.XRepository.Old is not in the interface"},
		{"embedded queries", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context) error }\n",
			"postgres/p.go": "package postgres\n\nimport \"context\"\n\ntype Queries struct{}\n\n" +
				"func (*Queries) Ping(ctx context.Context) error { return nil }\n\n" +
				"func (*XRepository) Get(ctx context.Context) error { return nil }\n\n" +
				"type XRepository struct{ *Queries }\n",
			"cache/c.go": ca,
		}, "method postgres.XRepository.Ping is promoted from the embedded field Queries and is not in the interface repository.XRepository: " +
			"hold sqlc's Queries and other helpers in a named field, never embedded"},
		{"no context", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(id string) error }\n",
			"postgres/p.go":   pg, "cache/c.go": ca,
		}, "method Get must take context.Context as its first parameter"},
		{"no error", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context) string }\n",
			"postgres/p.go":   pg, "cache/c.go": ca,
		}, "method Get must return error as its last result"},
		{"generic", map[string]string{
			"repository/r.go": repoHead + "type XRepository[T any] interface{ Get(ctx context.Context) (T, error) }\n",
			"postgres/p.go":   pg, "cache/c.go": ca,
		}, "type parameters are not supported"},
		{"label collision", map[string]string{
			"repository/r.go": repoHead + "type ABTestRepository interface{ Get(ctx context.Context) error }\ntype AbTestRepository interface{ Get(ctx context.Context) error }\n",
			"postgres/p.go":   "package postgres\n",
			"cache/c.go":      "package cache\n",
		}, "generates the same files as repository.ABTestRepository"},
		{"unexported type in a signature", map[string]string{
			"repository/r.go": repoHead + "type item struct{}\ntype XRepository interface{ Get(ctx context.Context) ([]*item, error) }\n",
			"postgres/p.go":   pg, "cache/c.go": ca,
		}, "method Get uses unexported type repository.item"},
		{"unexported type nested in a map and a func", map[string]string{
			"repository/r.go": repoHead + "type item struct{}\ntype XRepository interface{ Get(ctx context.Context, f func(map[string]item)) error }\n",
			"postgres/p.go":   pg, "cache/c.go": ca,
		}, "uses unexported type repository.item"},
		{"missing storage struct", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context) error }\n",
			"postgres/p.go":   "package postgres\n",
			"cache/c.go":      ca,
		}, "postgres.XRepository: struct not declared"},
		{"missing next field", map[string]string{
			"repository/r.go": repoHead + "type XRepository interface{ Get(ctx context.Context) error }\n",
			"postgres/p.go":   pg,
			"cache/c.go":      "package cache\n\ntype XRepository struct{}\n",
		}, "struct needs a field `next repository.XRepository`"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			dir := tempUnderTestdata(t)
			root := importRoot + rel(t, mustAbs(t, "testdata"), dir)
			for name, content := range tc.files {
				path := filepath.Join(dir, filepath.FromSlash(name))
				require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
				require.NoError(t, os.WriteFile(path, []byte(strings.ReplaceAll(content, "{{ROOT}}", root)), 0o644))
			}
			_, err := Generate(dir)
			require.Error(t, err)
			assert.Contains(t, err.Error(), tc.want)
		})
	}
}

func TestSnake(t *testing.T) {
	assert.Equal(t, "health", snake("Health"))
	assert.Equal(t, "task_template", snake("TaskTemplate"))
	assert.Equal(t, "http_client", snake("HTTPClient"))
}

func mustAbs(t *testing.T, p string) string {
	t.Helper()
	a, err := filepath.Abs(p)
	require.NoError(t, err)
	return a
}

// tempUnderTestdata makes a scratch module-internal directory: it must live
// inside the backend module so that its imports resolve.
func tempUnderTestdata(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp(mustAbs(t, "testdata"), "tmp-")
	require.NoError(t, err)
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	return dir
}

// copyFixture copies testdata/<name>/internal without generated files and
// repoints its imports at the copy. It returns the copy's internal directory.
func copyFixture(t *testing.T, name string) string {
	t.Helper()
	src := mustAbs(t, filepath.Join("testdata", name, "internal"))
	tmp := tempUnderTestdata(t)
	dst := filepath.Join(tmp, "internal")
	oldRoot := importRoot + name + "/internal"
	newRoot := importRoot + rel(t, mustAbs(t, "testdata"), dst)
	require.NoError(t, filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || strings.HasSuffix(p, genSuffix) {
			return err
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		out := filepath.Join(dst, rel(t, src, p))
		if err := os.MkdirAll(filepath.Dir(out), 0o755); err != nil {
			return err
		}
		return os.WriteFile(out, []byte(strings.ReplaceAll(string(b), oldRoot, newRoot)), 0o644)
	}))
	return dst
}

// A real implementation that arrives through an embedded helper counts as
// hand-written: it must not be shadowed by a generated stub.
func TestPromotedMethodIsNotStubbed(t *testing.T) {
	dir := tempUnderTestdata(t)
	root := importRoot + rel(t, mustAbs(t, "testdata"), dir)
	files := map[string]string{
		"repository/r.go": "package repository\n\nimport \"context\"\n\ntype XRepository interface {\n\tPing(ctx context.Context) error\n\tGet(ctx context.Context) error\n}\n",
		"postgres/p.go": "package postgres\n\nimport \"context\"\n\ntype base struct{}\n\nfunc (base) Ping(ctx context.Context) error { return nil }\n\n" +
			"type XRepository struct{ base }\n",
		"cache/c.go": "package cache\n\nimport \"" + root + "/repository\"\n\ntype XRepository struct{ next repository.XRepository }\n",
	}
	for name, content := range files {
		path := filepath.Join(dir, filepath.FromSlash(name))
		require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
		require.NoError(t, os.WriteFile(path, []byte(content), 0o644))
	}
	res, err := Generate(dir)
	require.NoError(t, err)
	assert.Equal(t, []string{"postgres.XRepository.Get"}, res.Stubs)
	assert.NotContains(t, string(res.Files[filepath.Join(dir, "postgres", "x_gen.go")]), ") Ping(")
}

// queryLogRunTest is dropped into the generated fixture's repolog package by
// TestQueryLogOutputRuns. It drives every generated method, with arguments
// that must never reach the log.
const queryLogRunTest = `package repolog_test

import (
	"context"
	"errors"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	real "github.com/homeganizr/homeganizr/backend/internal/repolog"

	"{{ROOT}}/repolog"
	"{{ROOT}}/repository"
	fixtime "{{ROOT}}/tm"
)

const argumentValue = "argument-that-must-not-be-logged"

type fake struct{ delay time.Duration }

func (f fake) Get(ctx context.Context, id string) (repository.Item, error) {
	time.Sleep(f.delay)
	return repository.Item{ID: argumentValue}, nil
}
func (fake) List(context.Context, time.Time, ...repository.Option) ([]repository.Item, int, error) {
	return nil, 0, errors.New(argumentValue)
}
func (fake) Save(context.Context, repository.Item) error { return nil }
func (fake) Link(context.Context, *url.URL, fixtime.Stamp) (*url.URL, error) { return nil, nil }
func (fake) Ping(context.Context) error { return nil }
func (fake) Shadow(context.Context, string, int, error, bool) error { return nil }

func TestGeneratedQueryLog(t *testing.T) {
	logger, rec := logtest.New(t)
	ctx := observability.WithLogger(context.Background(), logger)
	w := repolog.NewWidgetRepository(fake{delay: 20 * time.Millisecond}, real.NewQueryLog(10*time.Millisecond))

	item, err := w.Get(ctx, argumentValue)
	if err != nil || item.ID != argumentValue {
		t.Fatalf("result not passed through: %v %v", item, err)
	}
	if _, _, err := w.List(ctx, time.Now(), func(*repository.Item) {}); err == nil || err.Error() != argumentValue {
		t.Fatalf("error not passed through: %v", err)
	}
	_ = w.Save(ctx, repository.Item{ID: argumentValue})
	_, _ = w.Link(ctx, &url.URL{Host: argumentValue}, 7)
	_ = w.Ping(ctx)
	_ = w.Shadow(ctx, argumentValue, 1, errors.New(argumentValue), true)

	if strings.Contains(rec.Text(), argumentValue) {
		t.Fatalf("an argument, a result or an error reached the log:\n%s", rec.Text())
	}
	calls := rec.Find("repository call")
	if len(calls) != 6 {
		t.Fatalf("want one debug line per call, got %d:\n%s", len(calls), rec.Text())
	}
	got := map[string]string{}
	for _, l := range calls {
		if l.Level != "DEBUG" || l.Str("repository") != "widget" {
			t.Fatalf("unexpected line %+v", l)
		}
		got[l.Str("operation")] = l.Str("outcome")
	}
	want := map[string]string{"Get": "ok", "List": "error", "Save": "ok", "Link": "ok", "Ping": "ok", "Shadow": "ok"}
	for k, v := range want {
		if got[k] != v {
			t.Fatalf("operation %s: outcome %q, want %q", k, got[k], v)
		}
	}
	slow := rec.Find("slow query")
	if len(slow) != 1 || slow[0].Level != "WARN" || slow[0].Str("operation") != "Get" {
		t.Fatalf("want one slow query warn for Get, got %+v", slow)
	}
	if n := len(rec.AtLevel("INFO")) + len(rec.AtLevel("ERROR")); n != 0 {
		t.Fatalf("the query log writes at debug and warn only:\n%s", rec.Text())
	}
}
`

// TestQueryLogOutputRuns generates the fixture and runs its query-log
// wrappers, every signature shape of the fixture, with the real QueryLog:
// a Debug line per call, a slow-query Warn, nothing at Info, no argument,
// result or error text in the log.
func TestQueryLogOutputRuns(t *testing.T) {
	if testing.Short() {
		t.Skip("builds and runs a test of the generated code")
	}
	goBin, err := exec.LookPath("go")
	if err != nil {
		t.Skip("the go command is not on PATH")
	}
	dir := copyFixture(t, "ok")
	res, err := Generate(dir)
	require.NoError(t, err)
	_, err = res.Apply()
	require.NoError(t, err)
	root := importRoot + rel(t, mustAbs(t, "testdata"), dir)
	require.NoError(t, os.WriteFile(filepath.Join(dir, packageQueryLog, "run_test.go"),
		[]byte(strings.ReplaceAll(queryLogRunTest, "{{ROOT}}", root)), 0o644))

	cmd := exec.CommandContext(t.Context(), goBin, "test", "-count=1", "./"+packageQueryLog)
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	require.NoError(t, err, "%s", out)
}
