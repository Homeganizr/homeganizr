package observability

import (
	"context"
	"log/slog"
)

// Refused logs, at Warn, a request the app refused: the status sent, the rule
// it broke, the contract field or parameter it is about (when there is one)
// and the client-safe reason. Call it once, where the request is refused.
//
// Never pass the rejected value, the body, the schema or a third-party
// error message: they can quote what the client sent. The field and the
// reason name only what the contract names.
func Refused(ctx context.Context, status int, rule, field, reason string) {
	attrs := make([]slog.Attr, 0, 4)
	attrs = append(attrs, slog.Int(KeyStatus, status), slog.String(KeyRule, rule))
	if field != "" {
		attrs = append(attrs, slog.String(KeyField, field))
	}
	if reason != "" {
		attrs = append(attrs, slog.String(KeyReason, reason))
	}
	FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "request refused", attrs...)
}

// Rules for refusals that several packages report.
const (
	RuleBodyTooLarge     = "body_too_large"
	RuleUnknownRoute     = "unknown_route"
	RuleMethodNotAllowed = "method_not_allowed"
	RuleContentType      = "content_type"
)
