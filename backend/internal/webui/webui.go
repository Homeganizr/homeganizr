// Package webui serves the built web app (the Flutter app of app/) from the same origin as the API.
//
// The files are read once, when the handler is built, into a table of exact
// names. A request is looked up in that table and nowhere else, so no path
// can reach a file that is not in it: there is no directory to list and no
// disk to climb out of.
//
// A GET or HEAD for a path that is no file answers index.html, so that a
// route of the web app still works after a reload. A path that looks like a
// file (its last part has a dot, or it lies in a folder of the build) and is
// none is not found: a page in the place of a script or a font would break the
// app in ways that are hard to read. The caller decides which paths belong to
// the API; they never reach this package.
//
// The names of the build carry no content hash, so a browser asks again for
// each file and gets 304 while nothing changed. That holds for the page too:
// after an upgrade, opening the app or loading it again gives the new build. An
// old one can still run: in a window that stayed open, or when "Back" from
// another site takes the page from the browser's cache without a question. It
// then hears the server's version and offers to load the new one.
//
// Nothing is compressed here. That is the reverse proxy's work.
package webui

import (
	"bytes"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"path"
	"strings"
	"time"
)

// distFS holds the built web app. The build copies app/build/web here (mise
// run build:web, and the Dockerfile). Without a build only .gitkeep is here, and
// Embedded reports ErrNoIndex.
//
//go:embed all:dist
var distFS embed.FS

// ErrNoIndex means the files hold no index.html: no web app is built in.
var ErrNoIndex = errors.New("webui: no index.html")

const (
	indexName    = "index.html"
	manifestName = "manifest.json"
	// The names in this folder carry the version of the font and its hash.
	hashedPrefix = "fallback_fonts/"

	cacheImmutable  = "public, max-age=31536000, immutable"
	cacheNever      = "no-store"
	cacheRevalidate = "no-cache"
)

// pagePolicy is the Content-Security-Policy of the page: nothing loads from
// another host, and no text that reaches the page can run as a script.
var pagePolicy = strings.Join([]string{
	"default-src 'none'",
	// The app's compiled scripts, and the WebAssembly of its renderer.
	"script-src 'self' 'wasm-unsafe-eval'",
	// The browser refuses a plain text where a script or HTML is expected.
	// Flutter's loader and its late parts go through policies of their own.
	"require-trusted-types-for 'script'",
	// Flutter writes style elements and style attributes at run time.
	"style-src 'self' 'unsafe-inline'",
	// 'self' is the tab's icon. Pictures are fetched with the session and
	// shown from memory.
	"img-src 'self' blob:",
	// The API, the live connection, and the app's own files: the fonts too,
	// which the renderer reads as bytes.
	"connect-src 'self'",
	"manifest-src 'self'",
	// The PDF of a label, in a hidden frame, to print it.
	"frame-src blob:",
	// No service worker: it could keep an old build alive.
	"worker-src 'none'",
	"object-src 'none'",
	"base-uri 'self'",
	"form-action 'self'",
	"frame-ancestors 'none'",
}, "; ")

// pageHeaders are sent with the page only: it is not to be framed by another
// site, and does not tell another site which address it was opened at.
var pageHeaders = [][2]string{
	{"Content-Security-Policy", pagePolicy},
	{"X-Frame-Options", "DENY"},
	{"Referrer-Policy", "no-referrer"},
}

type file struct {
	data         []byte
	contentType  string
	cacheControl string
	etag         string
}

type handler struct {
	files    map[string]*file
	index    *file
	folders  map[string]bool // the top folders of the build
	notFound http.Handler
}

// Embedded serves the web app built into the binary. It returns ErrNoIndex
// when the binary was built without one (a checkout that never ran the web
// build): the caller then serves the API alone.
func Embedded(notFound http.Handler) (http.Handler, error) {
	sub, err := fs.Sub(distFS, "dist")
	if err != nil {
		return nil, fmt.Errorf("webui: %w", err)
	}
	return New(sub, notFound)
}

// New serves the regular files of fsys. Files and directories whose name
// starts with a dot are left out. notFound answers a path that cannot name a
// page or a file, and a missing file; nil means http.NotFoundHandler.
func New(fsys fs.FS, notFound http.Handler) (http.Handler, error) {
	if notFound == nil {
		notFound = http.NotFoundHandler()
	}
	h := &handler{files: map[string]*file{}, folders: map[string]bool{}, notFound: notFound}
	err := fs.WalkDir(fsys, ".", func(name string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if name == "." {
			return nil
		}
		if strings.HasPrefix(d.Name(), ".") {
			if d.IsDir() {
				return fs.SkipDir
			}
			return nil
		}
		if !d.Type().IsRegular() {
			return nil
		}
		data, err := fs.ReadFile(fsys, name)
		if err != nil {
			return err
		}
		h.files[name] = newFile(name, data)
		if folder, _, ok := strings.Cut(name, "/"); ok {
			h.folders[folder] = true
		}
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("webui: %w", err)
	}
	h.index = h.files[indexName]
	if h.index == nil {
		return nil, ErrNoIndex
	}
	return h, nil
}

func newFile(name string, data []byte) *file {
	f := &file{data: data, contentType: contentType(name), cacheControl: cacheRevalidate}
	if strings.HasPrefix(name, hashedPrefix) {
		f.cacheControl = cacheImmutable
	}
	sum := sha256.New()
	_, _ = sum.Write(data)
	if name == indexName {
		// A browser that gets 304 may keep the headers it has. New headers
		// make a new page.
		for _, h := range pageHeaders {
			_, _ = io.WriteString(sum, "\n"+h[0]+": "+h[1])
		}
	}
	f.etag = `"` + hex.EncodeToString(sum.Sum(nil)[:16]) + `"`
	return f
}

// contentTypes has every type that the build uses. The computer's own table is
// never asked: it differs from one system to the next, and the image has none.
var contentTypes = map[string]string{
	".css":   "text/css; charset=utf-8",
	".html":  "text/html; charset=utf-8",
	".ico":   "image/x-icon",
	".js":    "text/javascript; charset=utf-8",
	".json":  "application/json",
	".mjs":   "text/javascript; charset=utf-8",
	".otf":   "font/otf",
	".png":   "image/png",
	".svg":   "image/svg+xml",
	".ttf":   "font/ttf",
	".txt":   "text/plain; charset=utf-8",
	".wasm":  "application/wasm",
	".woff":  "font/woff",
	".woff2": "font/woff2",
}

// contentType is the type by extension. Any other file (.bin, .frag, a name
// without an extension) is bytes that only the app reads.
func contentType(name string) string {
	if name == manifestName {
		return "application/manifest+json"
	}
	if t, ok := contentTypes[path.Ext(name)]; ok {
		return t
	}
	return "application/octet-stream"
}

func (h *handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, http.StatusText(http.StatusMethodNotAllowed), http.StatusMethodNotAllowed)
		return
	}
	name, ok := lookupName(r)
	if !ok {
		h.missing(w, r)
		return
	}
	if f, found := h.files[name]; found {
		h.serve(w, r, f)
		return
	}
	top, _, _ := strings.Cut(name, "/")
	last := name[strings.LastIndex(name, "/")+1:]
	if h.folders[top] || strings.Contains(last, ".") {
		h.missing(w, r)
		return
	}
	h.serve(w, r, h.index)
}

// missing answers for a file that is not there. No cache keeps the failure:
// the name may exist in the next version.
func (h *handler) missing(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", cacheNever)
	h.notFound.ServeHTTP(w, r)
}

// lookupName turns the request path into a file name, or says it cannot be
// one. The root and a client route with a trailing slash name no file: "" is
// returned, and the page answers. Anything that is not a plain, clean,
// forward-slash path is refused, so a lookup never depends on how a path
// would be cleaned.
func lookupName(r *http.Request) (string, bool) {
	p := r.URL.Path
	if p == "/" {
		return "", true
	}
	// A %2F or %5C in the raw path decodes to a separator that was never
	// one in the request line. Such a path names nothing here.
	if raw := strings.ToLower(r.URL.RawPath); strings.Contains(raw, "%2f") || strings.Contains(raw, "%5c") {
		return "", false
	}
	if !strings.HasPrefix(p, "/") || strings.ContainsFunc(p, func(c rune) bool { return c == '\\' || c < 0x20 || c == 0x7f }) {
		return "", false
	}
	name := strings.TrimSuffix(p[1:], "/")
	if name == "" || !fs.ValidPath(name) {
		return "", false
	}
	for _, seg := range strings.Split(name, "/") {
		if strings.HasPrefix(seg, ".") {
			return "", false
		}
	}
	return name, true
}

func (h *handler) serve(w http.ResponseWriter, r *http.Request, f *file) {
	hd := w.Header()
	hd.Set("Content-Type", f.contentType)
	hd.Set("Cache-Control", f.cacheControl)
	hd.Set("X-Content-Type-Options", "nosniff")
	if f == h.index {
		for _, p := range pageHeaders {
			hd.Set(p[0], p[1])
		}
	}
	hd.Set("ETag", f.etag)
	// ServeContent answers HEAD, If-None-Match and Range. It takes the weak
	// form of a tag too (W/"..."), which a proxy that compresses makes of
	// ours. The zero time means no Last-Modified. The content type is already set.
	http.ServeContent(w, r, "", time.Time{}, bytes.NewReader(f.data))
}
