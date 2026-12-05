// Command errgen lists the error texts this module writes itself, so that
// the error attribute of a log line can tell our own text from a library's.
//
// It reads every non-test Go file under the given directories and collects
// the constant first argument of each fmt.Errorf and errors.New call: the
// wrapping prefixes ("ping database: %w") and the leaf messages ("not
// implemented"). observability.Err logs a layer of an error chain only when
// its text matches one of them; anything else is a library's text and is
// hidden. A call whose text is not a string literal is not listed, so its
// error is hidden too.
//
// Run it from the backend directory (mise run generate does):
//
//	go run ./tools/errgen
package main

import (
	"flag"
	"fmt"
	"os"
	"strings"
)

func main() {
	out := flag.String("out", "internal/observability/ownerrors_gen.go", "file to write")
	dirs := flag.String("dirs", "internal,cmd", "comma-separated directories to read")
	flag.Parse()

	formats, err := Collect(strings.Split(*dirs, ","))
	if err != nil {
		fmt.Fprintln(os.Stderr, "errgen:", err)
		os.Exit(1)
	}
	src, err := Render(formats)
	if err != nil {
		fmt.Fprintln(os.Stderr, "errgen:", err)
		os.Exit(1)
	}
	old, err := os.ReadFile(*out)
	if err == nil && string(old) == string(src) {
		return
	}
	if err := os.WriteFile(*out, src, 0o644); err != nil { //nolint:gosec // a generated source file, world-readable like the rest
		fmt.Fprintln(os.Stderr, "errgen:", err)
		os.Exit(1)
	}
	fmt.Println("errgen:", *out)
}
