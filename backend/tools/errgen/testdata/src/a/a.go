package a

import (
	"errors"
	"fmt"
)

var errSentinel = errors.New("sentinel 100%")

func f(err error, v string) error {
	if v == "" {
		return errSentinel
	}
	msg := "not a literal"
	_ = errors.New(msg)
	return fmt.Errorf("doing a: %w", err)
}
