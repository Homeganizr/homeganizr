package observability

import (
	"context"
	"sync"
)

type (
	householdIDKey  struct{}
	requestFactsKey struct{}
)

// requestFacts holds what is learnt about a request after its request line
// was set up (the household, once the request is identified), so that the
// line written when it completes can carry it.
type requestFacts struct {
	mu          sync.Mutex
	householdID string
}

func (f *requestFacts) setHouseholdID(id string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.householdID = id
}

func (f *requestFacts) household() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.householdID
}

// withRequestFacts gives a request the holder its request line reads.
func withRequestFacts(ctx context.Context) (context.Context, *requestFacts) {
	f := &requestFacts{}
	return context.WithValue(ctx, requestFactsKey{}, f), f
}

// WithHouseholdID returns a context whose log lines carry the household id,
// and records it for the request line of the request ctx belongs to. Call it
// once the request is identified. It is an id, never household content.
func WithHouseholdID(ctx context.Context, id string) context.Context {
	if f, ok := ctx.Value(requestFactsKey{}).(*requestFacts); ok {
		f.setHouseholdID(id)
	}
	return context.WithValue(ctx, householdIDKey{}, id)
}

func householdIDFrom(ctx context.Context) string {
	id, _ := ctx.Value(householdIDKey{}).(string)
	return id
}
