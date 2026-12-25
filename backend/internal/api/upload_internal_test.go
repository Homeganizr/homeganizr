package api

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"testing/synctest"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// deadlines is a connection that only notes until when it may be read.
type deadlines struct {
	http.ResponseWriter
	read time.Time
}

func (d *deadlines) SetReadDeadline(at time.Time) error { d.read = at; return nil }
func (d *deadlines) SetWriteDeadline(time.Time) error   { return nil }

type endless struct{ once int }

func (e *endless) Read(p []byte) (int, error) { return min(e.once, len(p)), nil }
func (e *endless) Close() error               { return nil }

// A file must keep a speed, and not only never stop.
func TestAnUploadThatTricklesIsGivenUp(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		// arrive reads parts of that size, one every second, and says how long
		// the connection let it.
		arrive := func(size int) time.Duration {
			conn := &deadlines{ResponseWriter: httptest.NewRecorder()}
			ctx := httptest.NewRequestWithContext(t.Context(), http.MethodPut, "/", nil)
			start := time.Now()
			u := &upload{ReadCloser: &endless{size}, conn: http.NewResponseController(conn), end: start.Add(3 * time.Minute), slowest: start.Add(uploadStart)}
			u.allow(ctx, u.conn.SetReadDeadline(u.next()))
			for !time.Now().After(conn.read) {
				_, err := u.Read(make([]byte, size))
				require.NoError(t, err)
				time.Sleep(time.Second)
			}
			return time.Since(start).Truncate(time.Second)
		}
		assert.Less(t, arrive(1), 25*time.Second)
		assert.Less(t, arrive(uploadSpeed/2), time.Minute)
		assert.Greater(t, arrive(uploadSpeed), 3*time.Minute-time.Second, "its whole time")
	})
}
