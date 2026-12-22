// Package webui serves the built web app from the same origin as the API.
//
// The files are read once, when the handler is built, into a table of exact
// names. A request is looked up in that table and nowhere else, so no path
// can reach a file that is not in it: there is no directory to list and no
// disk to climb out of.
//
// A GET or HEAD for a name that is not a file answers index.html, so that a
// route of the web app still works after a reload. The caller decides which
// paths belong to the API; they never reach this package.
package webui

import (
	"bytes"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"mime"
	"net/http"
	"path"
	"strings"
	"time"
)

// distFS holds the built web app. The build copies web/dist here (mise run
// build:web, and the Dockerfile). Without a build only .gitkeep is here, and
// Embedded reports ErrNoIndex.
//
//go:embed all:dist
var distFS embed.FS

// ErrNoIndex means the files hold no index.html: no web app is built in.
var ErrNoIndex = errors.New("webui: no index.html")

const (
	indexName = "index.html"
	// Vite writes every file whose name carries a content hash under assets/.
	assetsDir    = "assets"
	assetsPrefix = assetsDir + "/"

	cacheImmutable  = "public, max-age=31536000, immutable"
	cacheNever      = "no-store"
	cacheRevalidate = "no-cache"
)

type file struct {
	data         []byte
	contentType  string
	cacheControl string
	etag         string // empty for index.html, which is never cached
}

type handler struct {
	files    map[string]*file
	index    *file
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
// page or a file, and a missing file under assets/; nil means
// http.NotFoundHandler.
func New(fsys fs.FS, notFound http.Handler) (http.Handler, error) {
	if notFound == nil {
		notFound = http.NotFoundHandler()
	}
	h := &handler{files: map[string]*file{}, notFound: notFound}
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
	f := &file{data: data, contentType: contentType(name)}
	switch {
	case name == indexName:
		f.cacheControl = cacheNever
	case strings.HasPrefix(name, assetsPrefix):
		f.cacheControl = cacheImmutable
	default:
		f.cacheControl = cacheRevalidate
	}
	if name != indexName {
		sum := sha256.Sum256(data)
		f.etag = `"` + hex.EncodeToString(sum[:16]) + `"`
	}
	return f
}

// contentType is the type by extension. The standard table covers the
// common web types; the ones added are fonts and icons it lacks on a minimal
// system. An unknown extension is served as a download-safe octet stream.
func contentType(name string) string {
	switch path.Ext(name) {
	case ".woff2":
		return "font/woff2"
	case ".woff":
		return "font/woff"
	case ".txt":
		return "text/plain; charset=utf-8"
	case ".ico":
		return "image/x-icon"
	case ".webmanifest":
		return "application/manifest+json"
	case ".html", ".htm":
		return "text/html; charset=utf-8"
	case ".js", ".mjs":
		return "text/javascript; charset=utf-8"
	case ".css":
		return "text/css; charset=utf-8"
	}
	if t := mime.TypeByExtension(path.Ext(name)); t != "" {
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
		h.notFound.ServeHTTP(w, r)
		return
	}
	if f, found := h.files[name]; found {
		h.serve(w, r, f)
		return
	}
	// A missing hashed asset is a missing file, and so is the directory
	// itself. Answering with the page would hand HTML to a script tag, under
	// a cache rule meant for scripts. No cache keeps the failure: the name
	// may exist in the next version.
	if name == assetsDir || strings.HasPrefix(name, assetsPrefix) {
		w.Header().Set("Cache-Control", cacheNever)
		h.notFound.ServeHTTP(w, r)
		return
	}
	h.serve(w, r, h.index)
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
		// The page that starts the app: not to be framed by another site,
		// and not to tell another site which address it was opened at.
		hd.Set("X-Frame-Options", "DENY")
		hd.Set("Referrer-Policy", "no-referrer")
	}
	if f.etag != "" {
		hd.Set("ETag", f.etag)
	}
	// ServeContent answers HEAD, If-None-Match and Range. The zero time
	// means no Last-Modified. The content type is already set.
	http.ServeContent(w, r, "", time.Time{}, bytes.NewReader(f.data))
}
