// Package logtest captures what code logs, for tests that assert log lines.
//
// The recorder sits behind the application's real handler chain (JSON,
// with the context's ids added), so a test sees exactly the lines production
// would write, and can check that something is absent from them.
package logtest

import (
	"bytes"
	"context"
	"encoding/json"
	"log/slog"
	"strings"
	"sync"
	"testing"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Line is one decoded log line.
type Line struct {
	Level   string // DEBUG, INFO, WARN, ERROR
	Message string
	Attrs   map[string]any // every other key of the line
}

// Str returns attribute key as a string, or "".
func (l Line) Str(key string) string {
	s, _ := l.Attrs[key].(string)
	return s
}

// Recorder collects the JSON lines a logger writes.
type Recorder struct {
	t   testing.TB
	mu  sync.Mutex
	buf bytes.Buffer
}

// New returns a logger that records every line at Debug and above, and the
// recorder.
func New(t testing.TB) (*slog.Logger, *Recorder) {
	return NewAt(t, slog.LevelDebug)
}

// NewAt is New with a minimum level.
func NewAt(t testing.TB, level slog.Leveler) (*slog.Logger, *Recorder) {
	t.Helper()
	r := &Recorder{t: t}
	return observability.NewLogger(r, level), r
}

// Discard returns a logger that writes nothing, for a test that does not
// look at the log.
func Discard() *slog.Logger { return slog.New(slog.DiscardHandler) }

// Context returns ctx carrying a recording logger, and the recorder.
func Context(t testing.TB, ctx context.Context) (context.Context, *Recorder) {
	t.Helper()
	l, r := New(t)
	return observability.WithLogger(ctx, l), r
}

func (r *Recorder) Write(p []byte) (int, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.buf.Write(p)
}

// Text is everything written so far, as written.
func (r *Recorder) Text() string {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.buf.String()
}

// Lines decodes every line written so far.
func (r *Recorder) Lines() []Line {
	r.t.Helper()
	var out []Line
	for raw := range strings.Lines(r.Text()) {
		var m map[string]any
		if err := json.Unmarshal([]byte(raw), &m); err != nil {
			r.t.Fatalf("log line is not JSON: %v: %s", err, raw)
		}
		l := Line{Attrs: m}
		l.Level, _ = m[slog.LevelKey].(string)
		l.Message, _ = m[slog.MessageKey].(string)
		delete(m, slog.LevelKey)
		delete(m, slog.MessageKey)
		delete(m, slog.TimeKey)
		out = append(out, l)
	}
	return out
}

// Find returns the lines with this message.
func (r *Recorder) Find(msg string) []Line {
	r.t.Helper()
	var out []Line
	for _, l := range r.Lines() {
		if l.Message == msg {
			out = append(out, l)
		}
	}
	return out
}

// One returns the only line with this message, failing the test when there
// is not exactly one.
func (r *Recorder) One(msg string) Line {
	r.t.Helper()
	found := r.Find(msg)
	if len(found) != 1 {
		r.t.Fatalf("want exactly one %q line, got %d:\n%s", msg, len(found), r.Text())
		return Line{}
	}
	return found[0]
}

// AtLevel returns the lines at level ("ERROR", "WARN", "INFO", "DEBUG").
func (r *Recorder) AtLevel(level string) []Line {
	r.t.Helper()
	var out []Line
	for _, l := range r.Lines() {
		if l.Level == level {
			out = append(out, l)
		}
	}
	return out
}
