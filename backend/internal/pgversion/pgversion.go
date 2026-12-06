// Package pgversion is the oldest PostgreSQL the app runs on, checked by
// `migrate` and by `serve` before they do anything else.
package pgversion

import (
	"errors"
	"fmt"
	"strconv"
)

// Min is the oldest PostgreSQL the app runs on, as server_version_num: 15.
// Before it, every role may create objects in schema public by default,
// which lets a role plant functions the migrations would run, and the checks
// serve makes of its database role would not hold.
const Min = 150000

// ErrTooOld refuses a PostgreSQL older than Min.
var ErrTooOld = errors.New("PostgreSQL 15 or later is required: upgrade the database server (see docs/deployment.md)")

// Query returns server_version_num.
const Query = "SELECT pg_catalog.current_setting('server_version_num')"

// Check checks a server_version_num value, as Query returns it.
func Check(versionNum string) error {
	n, err := strconv.Atoi(versionNum)
	if err != nil {
		return fmt.Errorf("read the server version: %w", err)
	}
	if n < Min {
		return ErrTooOld
	}
	return nil
}
