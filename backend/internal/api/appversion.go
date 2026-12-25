package api

import (
	"encoding/json"
	"net/http"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const (
	// HeaderAppVersion is the request header in which the app says its version.
	HeaderAppVersion = "Homeganizr-App-Version"
	// queryAppVersion says it on an operation that upgrades the connection: a
	// browser cannot set a header on a WebSocket handshake.
	queryAppVersion = "app_version"

	codeAppTooOld = "app_too_old"
)

// appVersion refuses a request of an app older than the server works with
// (426 app_too_old), except for the operations the contract marks
// x-any-app-version. It is the first step after routing: the body is not
// read, no session is looked up and no cookie is set or cleared. A request
// that names no version, or none that can be read, goes on; so does an MCP
// tool call, whose request carries no headers.
func (c *contract) appVersion(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		key := routeKey(r)
		tooOld := appversion.TooOld(r.Header.Get(HeaderAppVersion)) ||
			c.upgrade[key] && appversion.TooOld(r.URL.Query().Get(queryAppVersion))
		if !tooOld || c.anyApp[key] {
			next.ServeHTTP(w, r)
			return
		}
		refuseAppTooOld(w, r, c.upgrade[key])
	})
}

func refuseAppTooOld(w http.ResponseWriter, r *http.Request, upgrade bool) {
	ctx := r.Context()
	// A 426 must name, in Upgrade, a protocol the server would accept, and
	// Upgrade must be listed in Connection (RFC 9110, 15.5.22 and 7.8). What
	// has to change here is the app and not the protocol, so each answer names
	// the protocol its address already speaks: WebSocket for the live
	// connection, HTTP/1.1 for the rest. A client that obeys the header alone
	// gains nothing and breaks nothing. Both headers concern one connection
	// only, so a proxy in front of the server drops them.
	protocol := "HTTP/1.1"
	if upgrade {
		protocol = "websocket"
	}
	w.Header().Set("Upgrade", protocol)
	w.Header().Set("Connection", "Upgrade")
	observability.Refused(ctx, http.StatusUpgradeRequired, codeAppTooOld, "", i18n.Render(i18n.English, i18n.ErrorAppTooOld, nil))
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusUpgradeRequired)
	// As in writeJSONError: a write error means the client is gone.
	_ = json.NewEncoder(w).Encode(gen.AppTooOld{
		Code: codeAppTooOld, Message: i18n.RenderContext(ctx, i18n.ErrorAppTooOld, nil), MinimumAppVersion: appversion.Minimum,
	})
}
