// Package blob keeps the picture files: in a folder on disk, or in an object
// store that speaks the S3 protocol. Both do the same four things and nothing
// else, and neither ever gives a file an address: the app reads it and sends it
// itself, after the checks any household data gets.
package blob

import (
	"context"
	"errors"
	"fmt"
	"regexp"
)

// Store keeps files by name. A name is one the server made (see Name): no part
// of it ever comes from a request, and a store refuses any other.
type Store interface {
	// Put keeps a file, whole or not at all. It replaces one of the same name.
	Put(ctx context.Context, name string, content []byte) error
	// Get returns a file, or ErrNotFound.
	Get(ctx context.Context, name string) ([]byte, error)
	// Delete erases a file, and everything a Put that failed left of it. It
	// is no error when there is none. When it returns nil, nothing is left.
	Delete(ctx context.Context, name string) error
	// Check says at start-up whether files can be kept, and kept private.
	Check(ctx context.Context) error
}

var (
	// ErrNotFound: there is no file of that name.
	ErrNotFound = errors.New("no such stored file")
	// ErrBadName: the name is not one Name makes.
	ErrBadName = errors.New("not the name of a stored file")
	// ErrPublic: anyone could read the files.
	ErrPublic = errors.New("the picture bucket can be read without its credentials: make it private")
	// ErrUnusable: Check failed for a reason only the operator can remove.
	ErrUnusable = errors.New("the picture storage cannot be used as it is set up")
)

// Size is which copy of a picture a file is.
type Size string

const (
	Large Size = "large"
	Small Size = "small"
)

// Sizes are the files of one picture.
var Sizes = []Size{Large, Small}

// Name is the name of the file that holds one copy of the picture stored under
// key: 32 hexadecimal digits the server drew at random.
func Name(key string, size Size) string { return key + "-" + string(size) + ".jpg" }

var namePattern = regexp.MustCompile(`^[0-9a-f]{32}-(large|small)\.jpg$`)

func checkName(name string) error {
	if !namePattern.MatchString(name) {
		return ErrBadName
	}
	return nil
}

// maxFile is the most bytes a stored file is read for. The app writes files of
// some hundred kilobytes: anything far larger is not one of them.
const maxFile = 32 << 20

var errTooLarge = fmt.Errorf("a stored file is larger than any the app writes: %w", ErrUnusable)
