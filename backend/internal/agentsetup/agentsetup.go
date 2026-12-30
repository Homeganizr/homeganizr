// Package agentsetup serves the public page that tells an AI agent how to
// connect to this install's MCP endpoint.
//
// The page is made once, when the server starts, from the public web origin
// and the server's version, and from nothing else: it is the same for every
// caller, and it can hold no token and nothing about the household. It never
// reads the request's Host header.
package agentsetup

import (
	"bytes"
	"crypto/sha256"
	_ "embed" // the page's text
	"encoding/hex"
	"net/http"
	"strings"
	"time"
)

// Path is the page's address on the app's own origin. The app copies it
// (app/lib/features/me) and the development proxy passes it on to the
// server (app/tool/web_origin.dart).
const Path = "/mcp-setup.md"

//go:embed page.md
var page string

// New serves the page of the install at origin (scheme and host, no path),
// running version. It answers GET and HEAD.
func New(origin, version string) http.Handler {
	body := []byte(strings.NewReplacer(
		"{{address}}", origin+"/mcp",
		"{{me}}", origin+"/me",
		"{{version}}", version,
	).Replace(page))
	sum := sha256.Sum256(body)
	etag := `"` + hex.EncodeToString(sum[:16]) + `"`
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("Content-Type", "text/markdown; charset=utf-8")
		h.Set("X-Content-Type-Options", "nosniff")
		// Asked again each time, as the web app's files are: an upgrade or a
		// new public address shows at once, and costs a 304 otherwise.
		h.Set("Cache-Control", "no-cache")
		h.Set("ETag", etag)
		http.ServeContent(w, r, "", time.Time{}, bytes.NewReader(body))
	})
}
