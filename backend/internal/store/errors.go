package store

import "errors"

// ErrNotImplemented is returned by the storage stubs that repogen generates
// for interface methods nobody has written yet. `mise run check-generated`
// fails while any remain.
var ErrNotImplemented = errors.New("not implemented")

// ErrNotFound is returned when the row asked for does not exist, or is not
// visible to the transaction (another household's row looks the same).
var ErrNotFound = errors.New("not found")

// ErrEmailInUse is returned when a credential's email already belongs to a
// member of the deployment, without regard to case.
var ErrEmailInUse = errors.New("email already in use")

// ErrHouseholdExists is returned when the server has its household already.
var ErrHouseholdExists = errors.New("the household already exists")
