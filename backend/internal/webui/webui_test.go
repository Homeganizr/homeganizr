package webui_test

import (
	"bufio"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/webui"
)

const (
	indexBody  = "<!doctype html><title>the page</title>"
	assetBody  = "console.log('app')"
	secretBody = "SECRET-OUTSIDE-THE-WEB-ROOT"
)

func site() fstest.MapFS {
	return fstest.MapFS{
		"index.html":           {Data: []byte(indexBody)},
		"assets/app-1a2b.js":   {Data: []byte(assetBody)},
		"assets/app-1a2b.css":  {Data: []byte("body{}")},
		"assets/font-9f.woff2": {Data: []byte("wOF2....")},
		"favicon.svg":          {Data: []byte("<svg/>")},
		"robots.txt":           {Data: []byte("User-agent: *")},
		"main.dart.js":         {Data: []byte("main()")},
		"manifest.json":        {Data: []byte("{}")},
		"version.json":         {Data: []byte("{}")},
		"icons/icon-192.png":   {Data: []byte("PNG")},
		"assets/NOTICES":       {Data: []byte("notices")},
		"assets/a.ttf":         {Data: []byte("ttf")},
		"assets/a.otf":         {Data: []byte("otf")},
		"assets/a.bin":         {Data: []byte("bin")},
		"assets/a.frag":        {Data: []byte("<script>")},
		".gitkeep":             {Data: []byte("")},

		"canvaskit/chromium/canvaskit.wasm":     {Data: []byte("\x00asm")},
		"fallback_fonts/notosans/v42/o-0.woff2": {Data: []byte("wOF2")},
		".env":                                  {Data: []byte("TOKEN=hidden")},
		"assets/.hidden":                        {Data: []byte("hidden")},
		".git/config":                           {Data: []byte("hidden")},
	}
}

func newHandler(t *testing.T) http.Handler {
	t.Helper()
	h, err := webui.New(site(), http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "custom not found", http.StatusNotFound)
	}))
	require.NoError(t, err)
	return h
}

func do(t *testing.T, h http.Handler, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), method, target, nil))
	return rec
}

func TestAClientRouteAnswersTheIndexPage(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/", "/rooms/abc", "/rooms/abc/", "/assetsx", "/some/deep/route", "/index.html", "/api-assets/app", "/room.s/abc"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			t.Run(method+" "+target, func(t *testing.T) {
				rec := do(t, h, method, target)
				assert.Equal(t, http.StatusOK, rec.Code)
				assert.Equal(t, "text/html; charset=utf-8", rec.Header().Get("Content-Type"))
				assert.Equal(t, fmt.Sprint(len(indexBody)), rec.Header().Get("Content-Length"))
				if method == http.MethodGet {
					assert.Equal(t, indexBody, rec.Body.String())
				} else {
					assert.Empty(t, rec.Body.String())
				}
			})
		}
	}
}

// The names of a Flutter build hold no content hash, so everything is asked
// for again, the page included. Only the fallback fonts have fixed names.
func TestCacheHeaders(t *testing.T) {
	h := newHandler(t)
	const again, forever = "no-cache", "public, max-age=31536000, immutable"
	for target, cache := range map[string]string{
		"/": again, "/index.html": again, "/rooms/abc": again,
		"/main.dart.js": again, "/manifest.json": again, "/version.json": again, "/favicon.svg": again, "/robots.txt": again,
		"/assets/app-1a2b.js": again, "/assets/a.ttf": again, "/assets/NOTICES": again, "/icons/icon-192.png": again,
		"/canvaskit/chromium/canvaskit.wasm":     again,
		"/fallback_fonts/notosans/v42/o-0.woff2": forever,
	} {
		t.Run(target, func(t *testing.T) {
			rec := do(t, h, http.MethodGet, target)
			assert.Equal(t, http.StatusOK, rec.Code)
			assert.Equal(t, cache, rec.Header().Get("Cache-Control"))
			assert.Equal(t, "nosniff", rec.Header().Get("X-Content-Type-Options"))
			assert.Regexp(t, `^"[0-9a-f]{32}"$`, rec.Header().Get("ETag"))
		})
	}
}

func TestFilesAreServedWithTheirType(t *testing.T) {
	h := newHandler(t)
	for target, want := range map[string]string{
		"/":                     "text/html; charset=utf-8",
		"/main.dart.js":         "text/javascript; charset=utf-8",
		"/assets/app-1a2b.css":  "text/css; charset=utf-8",
		"/assets/font-9f.woff2": "font/woff2",
		"/assets/a.ttf":         "font/ttf",
		"/assets/a.otf":         "font/otf",
		"/assets/a.bin":         "application/octet-stream",
		"/assets/a.frag":        "application/octet-stream",
		"/assets/NOTICES":       "application/octet-stream",
		"/favicon.svg":          "image/svg+xml",
		"/icons/icon-192.png":   "image/png",
		"/robots.txt":           "text/plain; charset=utf-8",
		"/version.json":         "application/json",
		"/manifest.json":        "application/manifest+json",

		"/canvaskit/chromium/canvaskit.wasm": "application/wasm",
	} {
		rec := do(t, h, http.MethodGet, target)
		assert.Equal(t, want, rec.Header().Get("Content-Type"), target)
	}
	assert.Equal(t, assetBody, do(t, h, http.MethodGet, "/assets/app-1a2b.js").Body.String())
}

func TestTypesDoNotComeFromTheComputer(t *testing.T) {
	require.NoError(t, mime.AddExtensionType(".frag", "text/html"))
	assert.Equal(t, "application/octet-stream", do(t, newHandler(t), http.MethodGet, "/assets/a.frag").Header().Get("Content-Type"))
}

func TestThePageHasItsSecurityHeaders(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/", "/index.html", "/rooms/abc"} {
		hd := do(t, h, http.MethodGet, target).Header()
		assert.Equal(t, "DENY", hd.Get("X-Frame-Options"))
		assert.Equal(t, "no-referrer", hd.Get("Referrer-Policy"))
		assert.Equal(t, "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; require-trusted-types-for 'script'; "+
			"style-src 'self' 'unsafe-inline'; img-src 'self' blob:; connect-src 'self'; manifest-src 'self'; frame-src blob:; worker-src 'none'; "+
			"object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'", hd.Get("Content-Security-Policy"))
	}
	assert.Empty(t, do(t, h, http.MethodGet, "/main.dart.js").Header().Get("Content-Security-Policy"))
}

func TestAnUnchangedFileIsNotSentAgain(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/", "/index.html", "/rooms/abc", "/main.dart.js", "/canvaskit/chromium/canvaskit.wasm", "/fallback_fonts/notosans/v42/o-0.woff2"} {
		first := do(t, h, http.MethodGet, target).Header()
		etag := first.Get("ETag")
		require.NotEmpty(t, etag, target)
		for name, tt := range map[string]struct {
			sent string
			want int
		}{
			"the tag":                         {etag, http.StatusNotModified},
			"the tag of a compressing proxy":  {"W/" + etag, http.StatusNotModified},
			"one of several":                  {`"other", W/` + etag, http.StatusNotModified},
			"the tag of another version":      {`"00000000000000000000000000000000"`, http.StatusOK},
			"the weak tag of another version": {`W/"00000000000000000000000000000000"`, http.StatusOK},
		} {
			t.Run(target+" "+name, func(t *testing.T) {
				req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, target, nil)
				req.Header.Set("If-None-Match", tt.sent)
				rec := httptest.NewRecorder()
				h.ServeHTTP(rec, req)
				assert.Equal(t, tt.want, rec.Code)
				assert.Equal(t, first.Get("Cache-Control"), rec.Header().Get("Cache-Control"))
				assert.Equal(t, etag, rec.Header().Get("ETag"))
				if tt.want == http.StatusNotModified {
					assert.Empty(t, rec.Body.String())
				}
			})
		}
	}
}

func TestATagFollowsTheContent(t *testing.T) {
	tag := func(index string) string {
		h, err := webui.New(fstest.MapFS{"index.html": {Data: []byte(index)}}, nil)
		require.NoError(t, err)
		return do(t, h, http.MethodGet, "/").Header().Get("ETag")
	}
	assert.Equal(t, tag("one"), tag("one"))
	assert.NotEqual(t, tag("one"), tag("two"))
}

func TestAMissingFileIsNotTheIndexPage(t *testing.T) {
	h := newHandler(t)
	// The directory itself is as missing as a file in it: no page, no listing.
	for _, target := range []string{"/assets/app-OLD.js", "/assets", "/assets/", "/assets/sub/", "/assets/missing", "/canvaskit", "/canvaskit/skwasm.js",
		"/icons/x", "/fallback_fonts/notosans/v42", "/flutter_service_worker.js", "/missing.js", "/missing.js/", "/rooms/a.b"} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := do(t, h, method, target)
			assert.Equal(t, http.StatusNotFound, rec.Code, method+" "+target)
			assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"), "a proxy must not keep the failure: "+target)
			assert.NotContains(t, rec.Body.String(), "the page", target)
			assert.NotContains(t, rec.Body.String(), "app-1a2b.js", target)
			if method == http.MethodGet {
				assert.Equal(t, "custom not found\n", rec.Body.String(), target)
			}
		}
	}
}

func TestOnlyReadsAreServed(t *testing.T) {
	h := newHandler(t)
	for _, method := range []string{http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete, http.MethodOptions, "BREW"} {
		for _, target := range []string{"/", "/rooms/abc", "/assets/app-1a2b.js"} {
			rec := do(t, h, method, target)
			assert.Equal(t, http.StatusMethodNotAllowed, rec.Code, method+" "+target)
			assert.Equal(t, "GET, HEAD", rec.Header().Get("Allow"))
			assert.NotContains(t, rec.Body.String(), "the page")
		}
	}
}

func TestDotFilesAreNeverServedNorListed(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/.env", "/.gitkeep", "/.git/config", "/assets/.hidden", "/.well-known/x", "/rooms/.secret"} {
		rec := do(t, h, http.MethodGet, target)
		assert.Equal(t, http.StatusNotFound, rec.Code, target)
		assert.NotContains(t, rec.Body.String(), "hidden")
		assert.NotContains(t, rec.Body.String(), "TOKEN")
	}
}

func TestPathsThatCouldClimbOutAreRefused(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{
		"/..", "/../", "/../index.html", "/../../etc/passwd", "/assets/../index.html", "/assets/../../x",
		"/%2e%2e/", "/%2e%2e/index.html", "/%2E%2E/%2E%2E/etc/passwd", "/assets/%2e%2e/index.html", "/.%2e/x",
		"/assets%2f..%2findex.html", "/assets%2Fapp-1a2b.js", "/..%2f..%2fetc%2fpasswd", "/assets%5capp-1a2b.js",
		"//", "//index.html", "/assets//app-1a2b.js", "/./index.html", "/assets/./app-1a2b.js",
		`/assets\app-1a2b.js`, `/..\index.html`, `/%5c..%5cindex.html`, "/assets/app-1a2b.js%00", "/%00", "/a%0ab",
	} {
		t.Run(target, func(t *testing.T) {
			req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
			u, err := url.ParseRequestURI(target)
			require.NoError(t, err)
			req.URL = u
			req.RequestURI = target
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			assert.Equal(t, http.StatusNotFound, rec.Code)
			assert.NotContains(t, rec.Body.String(), "the page")
			assert.NotContains(t, rec.Body.String(), "console.log")
		})
	}
}

// A real server over a real directory with a secret next to the web root,
// asked with the request line written by hand so that no client cleans it.
func TestNothingOutsideTheWebRootIsReadOverTheWire(t *testing.T) {
	parent := t.TempDir()
	root := filepath.Join(parent, "web")
	require.NoError(t, os.MkdirAll(filepath.Join(root, "assets"), 0o750))
	require.NoError(t, os.WriteFile(filepath.Join(parent, "secret.txt"), []byte(secretBody), 0o600))
	require.NoError(t, os.WriteFile(filepath.Join(root, "index.html"), []byte(indexBody), 0o600))
	require.NoError(t, os.WriteFile(filepath.Join(root, "assets", "app-1.js"), []byte(assetBody), 0o600))

	h, err := webui.New(os.DirFS(root), nil)
	require.NoError(t, err)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)

	for _, target := range []string{
		"/../secret.txt", "/%2e%2e/secret.txt", "/assets/../../secret.txt", "/assets/%2e%2e/%2e%2e/secret.txt",
		"/..%2fsecret.txt", "/assets%2f..%2f..%2fsecret.txt", "//secret.txt", `/..\secret.txt`, "/%5c..%5csecret.txt",
		"/./../secret.txt", "/assets/..;/..;/secret.txt", "/../web/index.html",
	} {
		status, body := rawGet(t, srv.Listener.Addr().String(), target)
		assert.NotContains(t, body, secretBody, target)
		assert.NotEqual(t, http.StatusOK, status, target)
	}
	// A directory is the page or nothing, never a listing.
	for _, target := range []string{"/assets", "/assets/", "/web", "/."} {
		_, body := rawGet(t, srv.Listener.Addr().String(), target)
		assert.NotContains(t, body, "app-1.js", target)
		assert.NotContains(t, body, "<pre>", target)
	}
	status, body := rawGet(t, srv.Listener.Addr().String(), "/assets/app-1.js")
	assert.Equal(t, http.StatusOK, status)
	assert.Equal(t, assetBody, body)
}

func rawGet(t *testing.T, addr, target string) (int, string) {
	t.Helper()
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", addr)
	require.NoError(t, err)
	defer func() { _ = conn.Close() }()
	_, err = fmt.Fprintf(conn, "GET %s HTTP/1.1\r\nHost: example.test\r\nConnection: close\r\n\r\n", target)
	require.NoError(t, err)
	res, err := http.ReadResponse(bufio.NewReader(conn), nil)
	require.NoError(t, err)
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(res.Body)
	require.NoError(t, err)
	return res.StatusCode, string(b)
}

func TestWithoutAnIndexThereIsNoWebApp(t *testing.T) {
	for name, fsys := range map[string]fstest.MapFS{
		"empty":             {},
		"only the keeper":   {".gitkeep": {Data: nil}},
		"an index in a sub": {"sub/index.html": {Data: []byte(indexBody)}},
		"an index dotfile":  {".index.html": {Data: []byte(indexBody)}},
	} {
		t.Run(name, func(t *testing.T) {
			h, err := webui.New(fsys, nil)
			assert.ErrorIs(t, err, webui.ErrNoIndex)
			assert.Nil(t, h)
		})
	}
}

// Whether the checkout has run the web build or not, the embedded files
// either serve a page or say there is none: they never fail. Where the build
// runs (the image's Go stage) HOMEGANIZR_REQUIRE_WEB=1 turns "none" into a
// failure, so that a wrong embed directive or a copy to the wrong folder
// cannot pass: the real embed must serve the real page and a real asset.
func TestEmbeddedFiles(t *testing.T) {
	version := os.Getenv("HOMEGANIZR_VERSION")
	// The page and the server are built as the same release, "v1.2.3" or
	// "1.2.3". Any other version (dev, a commit) is one the app does not send.
	require.False(t, appversion.TooOld(strings.TrimPrefix(version, "v")),
		"release %s is lower than %s, the lowest app version this server works with (appversion.Minimum): the server would refuse its own web app. Release a higher version", version, appversion.Minimum)

	required := os.Getenv("HOMEGANIZR_REQUIRE_WEB") == "1"
	h, err := webui.Embedded(nil)
	if err != nil {
		require.ErrorIs(t, err, webui.ErrNoIndex)
		require.False(t, required, "HOMEGANIZR_REQUIRE_WEB=1 and no index.html is embedded: the web build was not copied into internal/webui/dist")
		return
	}
	get := func(target, wantType string) string {
		t.Helper()
		rec := do(t, h, http.MethodGet, target)
		require.Equal(t, http.StatusOK, rec.Code, target)
		assert.Equal(t, wantType, rec.Header().Get("Content-Type"), target)
		assert.Equal(t, "no-cache", rec.Header().Get("Cache-Control"), target)
		assert.NotEmpty(t, rec.Header().Get("ETag"), target)
		return rec.Body.String()
	}
	const script = "text/javascript; charset=utf-8"
	page := get("/tasks", "text/html; charset=utf-8")
	assert.Contains(t, page, "<html", "the embedded index is a page")
	assert.Contains(t, page, `src="flutter_bootstrap.js"`)
	assert.Contains(t, page, `<base href="/">`, "the page's addresses are relative: a deep one needs the base")
	bootstrap := get("/flutter_bootstrap.js", script)
	assert.Contains(t, bootstrap, "main.dart.js")
	app := get("/main.dart.js", script)
	assert.NotEmpty(t, get("/canvaskit/chromium/canvaskit.wasm", "application/wasm"))
	get("/canvaskit/chromium/canvaskit.js", script)
	get("/canvaskit/canvaskit.js", script)
	get("/canvaskit/canvaskit.wasm", "application/wasm")
	get("/manifest.json", "application/manifest+json")

	// The app compares its version with the server's to say that a new one is
	// out. Without its own it would never say so.
	if version != "" {
		assert.True(t, strings.Contains(app, `"`+version+`"`), "main.dart.js does not hold the version %q", version)
	}

	// An old build must not live on in a service worker.
	assert.Equal(t, http.StatusNotFound, do(t, h, http.MethodGet, "/flutter_service_worker.js").Code)
	_, ours, found := strings.Cut(bootstrap, "_flutter.loader.load({")
	require.True(t, found, "flutter_bootstrap.js starts the app itself")
	assert.NotContains(t, ours, "serviceWorker")

	// Flutter's loader names Google's host, for a build that takes the
	// renderer from there. Ours says that it does not, and names no other.
	assert.Contains(t, bootstrap, `"useLocalCanvasKit":true`)
	assert.Contains(t, ours, `fontFallbackBaseUrl: "fallback_fonts/"`)
	assert.NotContains(t, ours, "://")
	assert.NotRegexp(t, `(?i)(src|href)\s*=\s*["']?(https?:)?//`, page)
}
