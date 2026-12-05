package api

import (
	"context"
	"net/http"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/go-chi/chi/v5"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// StrictHandler and StrictMiddleware are the generated strict-server function
// types. oapi-codegen declares them as aliases, so these are identical to
// gen.StrictHandlerFunc and gen.StrictMiddlewareFunc of any generated package.
type (
	StrictHandler    = func(ctx context.Context, w http.ResponseWriter, r *http.Request, request any) (any, error)
	StrictMiddleware = func(f StrictHandler, operationID string) StrictHandler
)

// PipelineConfig is what the pipeline needs besides the contract.
type PipelineConfig struct {
	// MaxBodyBytes limits request bodies (http.max-body-bytes).
	MaxBodyBytes int64
	// Strict runs around every operation, after decoding and before the
	// handler, with the operation name. It is the place for per-operation
	// checks that are not business rules. Authorisation (owner checks) lives
	// in the services, and authentication and household resolution happen
	// once per transport, before the pipeline, and travel in the context.
	Strict []StrictMiddleware
}

// Mount is what a generated package needs to register its operations in the
// pipeline. Its fields map one to one onto the generated ChiServerOptions and
// StrictHTTPServerOptions; see NewHandler for the real contract.
type Mount struct {
	// Router receives the operations' routes.
	Router chi.Router
	// RouteMiddlewares wrap every operation, after routing, in this order
	// (the first is the outermost). Generated code applies its Middlewares
	// in reverse, so pass ChiMiddlewares(m.RouteMiddlewares) to it.
	RouteMiddlewares []func(http.Handler) http.Handler
	// BindError answers path and query parameters that cannot be bound.
	BindError func(w http.ResponseWriter, r *http.Request, err error)
	// Strict is PipelineConfig.Strict.
	Strict []StrictMiddleware
	// RequestError and ResponseError are the strict handler's error handlers.
	RequestError  func(w http.ResponseWriter, r *http.Request, err error)
	ResponseError func(w http.ResponseWriter, r *http.Request, err error)
}

// NewPipeline builds the one handler every API operation goes through, over
// HTTP and over MCP alike: routing, body limit, contract validation of the
// operation the router chose (a JSON body read once, strictly, with exact
// property names; see strictjson.go), parameter binding, strict middlewares,
// then the handler, which receives the validated body. Errors are answered in
// the standard Error shape. A check added here applies to both transports;
// neither can reach an operation any other way.
//
// Transport concerns (request id, logging, metrics, panic recovery, the
// request deadline, and later authentication and household resolution) are
// not here: each transport does them once and puts the result in the context.
func NewPipeline(spec *openapi3.T, cfg PipelineConfig, mount func(Mount)) (http.Handler, error) {
	c := newContract(spec)
	r := chi.NewRouter()
	r.NotFound(NotFound)
	r.MethodNotAllowed(MethodNotAllowed)
	mount(Mount{
		Router:           r,
		RouteMiddlewares: []func(http.Handler) http.Handler{MaxBody(cfg.MaxBodyBytes), c.middleware},
		BindError:        BindError,
		Strict:           cfg.Strict,
		RequestError:     RequestError,
		ResponseError:    ResponseError,
	})
	return r, nil
}

// NewHandler is the pipeline for the real contract, serving h.
func NewHandler(h gen.StrictServerInterface, cfg PipelineConfig) (http.Handler, error) {
	spec, err := gen.GetSpec()
	if err != nil {
		return nil, err
	}
	return NewPipeline(spec, cfg, func(m Mount) {
		strict := gen.NewStrictHandlerWithOptions(h, m.Strict, gen.StrictHTTPServerOptions{
			RequestErrorHandlerFunc:  m.RequestError,
			ResponseErrorHandlerFunc: m.ResponseError,
		})
		gen.HandlerWithOptions(strict, gen.ChiServerOptions{
			BaseRouter:       m.Router,
			Middlewares:      ChiMiddlewares[gen.MiddlewareFunc](m.RouteMiddlewares),
			ErrorHandlerFunc: m.BindError,
		})
	})
}

// ChiMiddlewares converts route middlewares to a generated package's
// MiddlewareFunc, reversed: generated code wraps them in slice order, which
// makes the last one the outermost.
func ChiMiddlewares[M ~func(http.Handler) http.Handler](mws []func(http.Handler) http.Handler) []M {
	out := make([]M, 0, len(mws))
	for i := len(mws) - 1; i >= 0; i-- {
		out = append(out, M(mws[i]))
	}
	return out
}
