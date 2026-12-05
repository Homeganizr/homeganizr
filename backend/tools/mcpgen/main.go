// Command mcpgen generates one MCP tool per OpenAPI operation.
//
// It reads the API contract and writes internal/mcp/tools_gen.go: for every
// operation not marked "x-mcp: false", a tool named after the operationId
// (snake_case), described by the operation's summary and description, with a
// JSON input schema built from its path and query parameters and its JSON
// request body (properties marked readOnly left out, as a request must not
// send them), and the operation's method, path and parameter names, from
// which the runtime builds the HTTP request it sends through the API pipeline.
//
// Run it from the backend directory (mise run generate does):
//
//	go run ./tools/mcpgen
//
// See docs/architecture.md, "Agent access (MCP)".
package main

import (
	"flag"
	"fmt"
	"os"
)

func main() {
	spec := flag.String("spec", "../api/openapi.yaml", "path to the OpenAPI document")
	out := flag.String("out", "internal/mcp/tools_gen.go", "path of the generated Go file")
	pkg := flag.String("package", "mcp", "package of the generated file")
	runtime := flag.String("runtime", "", "import path of the MCP runtime package, when generating outside it")
	flag.Parse()

	src, err := Generate(*spec, Options{Package: *pkg, RuntimeImport: *runtime})
	if err != nil {
		fmt.Fprintln(os.Stderr, "mcpgen:", err)
		os.Exit(1)
	}
	if old, err := os.ReadFile(*out); err == nil && string(old) == string(src) {
		return
	}
	if err := os.WriteFile(*out, src, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "mcpgen:", err)
		os.Exit(1)
	}
	fmt.Println("mcpgen: wrote", *out)
}
