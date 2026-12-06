package api

import (
	"context"
	"errors"
	"log/slog"
	"net/http"

	"github.com/getkin/kin-openapi/openapi3"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Identifying a request is separate from how the proof arrives. A Carrier
// reads the proof a request carries (the session cookie today; a header for
// apps and access tokens later: adding one is adding a Carrier), and applies
// the protections that exist because of it, such as the cookie's
// cross-origin check. The Authenticator turns the proof into "this member of
// this household". What it finds is put in the context (auth.With, with the
// tenant), and nothing below this step knows which carrier brought it.
//
// The step runs after routing, for every operation, in the pipeline that HTTP
// and MCP share. An MCP tool call's request carries no header, so no carrier
// finds a proof in it: until access tokens exist, an operation the contract
// secures answers not_signed_in over MCP.

// Authenticator identifies the member a proof belongs to. It returns
// auth.ErrNotSignedIn for a proof that identifies nobody, and reports
// whether the session behind it was renewed.
type Authenticator interface {
	Authenticate(ctx context.Context, proof auth.Proof) (auth.Identity, bool, error)
}

// Carrier reads the proof a request carries and keeps it up to date on the
// client.
type Carrier interface {
	// Read returns the proof the request carries, and false when it carries
	// none this carrier may use.
	Read(r *http.Request) (auth.Proof, bool)
	// Renewed is called when the session behind the proof was renewed.
	Renewed(w http.ResponseWriter, proof auth.Proof)
	// Rejected is called when the proof identifies nobody.
	Rejected(w http.ResponseWriter, proof auth.Proof)
}

// codeNotSignedIn is the error code of a secured operation called without a
// valid proof.
const codeNotSignedIn = "not_signed_in"

// secured reports whether the contract requires a signed-in member for op:
// its own security requirements, or the document's when it has none.
func secured(spec *openapi3.T, op *openapi3.Operation) bool {
	reqs := spec.Security
	if op.Security != nil {
		reqs = *op.Security
	}
	return len(reqs) > 0
}

// authenticate identifies the request's member, when a carrier finds a
// proof, and returns ctx with the identity, its tenant, its household id for
// the log and the member's language. It answers 401 not_signed_in for a
// secured operation without a valid proof, and 500 when identifying fails;
// it then returns false.
func (c *contract) authenticate(ctx context.Context, w http.ResponseWriter, r *http.Request, secured bool) (context.Context, bool) {
	identified := false
	// The first carrier with a proof decides.
	if carrier, proof, found := c.findProof(r); found {
		id, renewed, err := c.auth.Authenticate(ctx, proof)
		switch {
		case errors.Is(err, auth.ErrNotSignedIn):
			carrier.Rejected(w, proof)
		case err != nil:
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "identifying the request failed", observability.Err(err))
			writeJSONError(w, http.StatusInternalServerError, "internal", i18n.RenderContext(ctx, i18n.ErrorInternalUnexpected, nil))
			return ctx, false
		default:
			ctx = auth.With(ctx, id)
			ctx = observability.WithHouseholdID(ctx, id.HouseholdID.String())
			// The member's saved language wins over Accept-Language.
			if tag, err := language.Parse(id.Language); err == nil {
				ctx = i18n.WithLanguage(ctx, tag)
			}
			if renewed {
				carrier.Renewed(w, proof)
			}
			identified = true
		}
	}
	if secured && !identified {
		observability.Refused(ctx, http.StatusUnauthorized, codeNotSignedIn, "", i18n.Render(i18n.English, i18n.ErrorNotSignedIn, nil))
		writeJSONError(w, http.StatusUnauthorized, codeNotSignedIn, i18n.RenderContext(ctx, i18n.ErrorNotSignedIn, nil))
		return ctx, false
	}
	return ctx, true
}

// findProof returns the first carrier that finds a proof in r, and the
// proof. Without an authenticator nobody can be identified, so it finds none.
func (c *contract) findProof(r *http.Request) (Carrier, auth.Proof, bool) {
	if c.auth == nil {
		return nil, auth.Proof{}, false
	}
	for _, carrier := range c.readers {
		if proof, ok := carrier.Read(r); ok {
			return carrier, proof, true
		}
	}
	return nil, auth.Proof{}, false
}
