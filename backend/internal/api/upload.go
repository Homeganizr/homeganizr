package api

import (
	"errors"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/go-chi/chi/v5"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// An operation the contract marks x-max-body-bytes takes a file instead of
// JSON. It is the only kind that has a body limit of its own, more time than
// the other requests, and a body the pipeline does not read: its handler reads
// it, once it has decided to, and nothing holds it before that. So a request
// refused for its session, its origin, a rate limit or a lack of room has cost
// the server no more than its headers.

const (
	maxBodyExtension = "x-max-body-bytes"
	fileContentType  = "application/octet-stream"
	// uploadStall is how long a file may stop arriving before the request is
	// given up.
	uploadStall = 20 * time.Second
	// uploadSpeed is the average a file must keep, in bytes a second, once
	// uploadStart is over: one that trickles does not hold its place for the
	// whole of the request's time.
	uploadSpeed = 8000
	uploadStart = 20 * time.Second
	// uploadRest is how long a file that is refused halfway may still arrive.
	uploadRest = time.Second
	// uploadAnswer is the time left to answer once a file's time is over.
	uploadAnswer = 10 * time.Second
)

// fileLimit is the x-max-body-bytes of an operation, 0 for one that takes JSON.
func fileLimit(op *openapi3.Operation) int64 {
	limit, _ := op.Extensions[maxBodyExtension].(float64)
	return int64(limit)
}

// routeKey is "METHOD /path/{template}" of the operation the router chose.
func routeKey(r *http.Request) string {
	rctx := chi.RouteContext(r.Context())
	if rctx == nil || len(rctx.RoutePatterns) == 0 {
		return r.Method + " "
	}
	return r.Method + " " + rctx.RoutePatterns[len(rctx.RoutePatterns)-1]
}

// maxBody is MaxBody with the limit of the operation: the server's for every
// one that takes JSON, its own for one that takes a file.
func (c *contract) maxBody(limit int64) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		json := MaxBody(limit)(next)
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if file := c.files[routeKey(r)]; file > 0 {
				limitBody(w, r, next, file, i18n.ErrorPayloadTooLargePicture)
				return
			}
			json.ServeHTTP(w, r)
		})
	}
}

// isFile reports whether a Content-Type names a file as it is. It is no type a
// form of another site can send without the browser asking first.
func isFile(contentType string) bool {
	mt, _, err := mime.ParseMediaType(contentType)
	return err == nil && mt == fileContentType
}

// refuseNotAFile answers a body that is not said to be a file.
func refuseNotAFile(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	observability.Refused(ctx, http.StatusUnsupportedMediaType, observability.RuleContentType, "", i18n.Render(i18n.English, i18n.ErrorUnsupportedMediaTypeNoFile, nil))
	writeJSONError(w, http.StatusUnsupportedMediaType, "unsupported_media_type", i18n.RenderContext(ctx, i18n.ErrorUnsupportedMediaTypeNoFile, nil))
}

// upload is the body of a request that brings a file. The connection's own
// limits (http.read-timeout, http.write-timeout) are too short for ten
// megabytes on a slow phone: they are moved while the file keeps arriving, and
// the request's deadline (UploadTimeout) bounds the whole.
type upload struct {
	io.ReadCloser
	conn *http.ResponseController
	end  time.Time
	// slowest is when what arrived so far would be too little.
	slowest time.Time
	// mu guards the two below, and the read deadline with them.
	mu                 sync.Mutex
	interrupted, whole bool
}

func newUpload(w http.ResponseWriter, r *http.Request) *upload {
	end, ok := r.Context().Deadline()
	if !ok {
		end = time.Now().Add(uploadStall)
	}
	u := &upload{ReadCloser: r.Body, conn: http.NewResponseController(w), end: end, slowest: time.Now().Add(uploadStart)}
	u.allow(r, u.conn.SetWriteDeadline(end.Add(uploadAnswer)))
	u.allow(r, u.conn.SetReadDeadline(u.next()))
	return u
}

// allow logs a deadline that could not be moved. A tool call has no connection
// of its own: its file is in memory already.
func (u *upload) allow(r *http.Request, err error) {
	if err != nil && !errors.Is(err, http.ErrNotSupported) {
		ctx := r.Context()
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "upload deadline not moved", observability.Err(err))
	}
}

func (u *upload) next() time.Time {
	next := time.Now().Add(uploadStall)
	for _, limit := range []time.Time{u.slowest, u.end} {
		if next.After(limit) {
			next = limit
		}
	}
	return next
}

// Interrupt makes the read that waits for more of the file fail now, or the
// next one. It may be called while another goroutine reads, and does nothing
// once the file is whole.
func (u *upload) Interrupt() {
	u.mu.Lock()
	defer u.mu.Unlock()
	if u.whole {
		return
	}
	u.interrupted = true
	_ = u.conn.SetReadDeadline(time.Now())
}

func (u *upload) Read(p []byte) (int, error) {
	n, err := u.ReadCloser.Read(p)
	u.mu.Lock()
	defer u.mu.Unlock()
	u.slowest = u.slowest.Add(time.Duration(n) * time.Second / uploadSpeed)
	if u.interrupted && err == nil {
		return n, nil // the deadline stays: the next read fails
	}
	next := u.next()
	switch {
	case errors.Is(err, io.EOF):
		u.whole = true
		// From now on the server watches the connection only
		// to notice that the client left.
		next = u.end.Add(uploadAnswer)
	case err != nil:
		// It is given up. net/http reads a little more of it before it answers:
		// a client that sends nothing does not hold the answer back.
		next = time.Now().Add(uploadRest)
	}
	_ = u.conn.SetReadDeadline(next) // the first one said whether it can be moved
	return n, err
}

// UploadTimeout gives a request its time: upload for the operations of the
// contract that take a file, normal for everything else. (A contract that
// cannot be read keeps the server from starting: see NewHandler.)
func UploadTimeout(normal, upload time.Duration) func(*http.Request) time.Duration {
	spec, err := gen.GetSpec()
	if err != nil {
		return func(*http.Request) time.Duration { return normal }
	}
	uploads := map[string][][]string{} // the paths of a method, in segments
	for path, item := range spec.Paths.Map() {
		for method, op := range item.Operations() {
			if fileLimit(op) > 0 {
				uploads[method] = append(uploads[method], strings.Split(path, "/"))
			}
		}
	}
	return func(r *http.Request) time.Duration {
		for _, path := range uploads[r.Method] {
			if matches(path, strings.Split(r.URL.Path, "/")) {
				return upload
			}
		}
		return normal
	}
}

func matches(template, path []string) bool {
	if len(template) != len(path) {
		return false
	}
	for i, segment := range template {
		if segment != path[i] && !strings.HasPrefix(segment, "{") {
			return false
		}
	}
	return true
}
