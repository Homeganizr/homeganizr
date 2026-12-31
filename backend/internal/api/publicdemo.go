package api

import (
	"context"
	"net/http"

	"github.com/getkin/kin-openapi/openapi3"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const codeNotInPublicDemo = "not_in_public_demo"

// refusedInPublicDemo reports whether a public demo refuses the operation:
// one that would lock its other visitors out, reach other people or publish
// something. The contract decides (x-public-demo).
func refusedInPublicDemo(op *openapi3.Operation) bool {
	return op.Extensions["x-public-demo"] == "refused"
}

// refuseInPublicDemo answers before the request is checked against the
// contract and before a file is read: nothing in it could change the answer.
func refuseInPublicDemo(ctx context.Context, w http.ResponseWriter) {
	observability.Refused(ctx, http.StatusForbidden, codeNotInPublicDemo, "", i18n.Render(i18n.English, i18n.ErrorNotInPublicDemo, nil))
	writeJSONError(w, http.StatusForbidden, codeNotInPublicDemo, i18n.RenderContext(ctx, i18n.ErrorNotInPublicDemo, nil))
}
