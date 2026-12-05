package repository

import "errors"

// ErrNotImplemented is returned by the storage stubs that repogen generates
// for interface methods nobody has written yet. `mise run check-generated`
// fails while any remain.
var ErrNotImplemented = errors.New("not implemented")
