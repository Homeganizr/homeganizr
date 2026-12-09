// Command mcpgen generates one MCP tool per OpenAPI operation.
//
// It reads the API contract and writes internal/mcp/tools_gen.go: for every
// operation not marked "x-mcp: false", a tool named after the operationId
// (snake_case), described by the operation's summary and description, with a
// JSON input schema built from its path and query parameters and its JSON
// request body (properties marked readOnly left out, as a request must not
// send them), and the operation's method, path and parameter names, from
// which the runtime builds the HTTP request it sends through the API pipeline.
// A tool is read-only for a GET or HEAD, or an operation marked
// "x-mcp-read-only: true", and destructive for a DELETE; a tool whose
// operation the contract secures names its group ("x-mcp-group", one of the
// document's "x-mcp-groups"). With -catalog it also writes the tool
// catalogue (package toolcatalog) that the household's limits and a token's
// scope are chosen from.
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
	catalog := flag.String("catalog", "", "path of the generated tool catalogue file (package toolcatalog), or empty for none")
	flag.Parse()

	src, err := Generate(*spec, Options{Package: *pkg, RuntimeImport: *runtime})
	if err != nil {
		fmt.Fprintln(os.Stderr, "mcpgen:", err)
		os.Exit(1)
	}
	write(*out, src)
	if *catalog != "" {
		src, err := GenerateCatalog(*spec, "toolcatalog")
		if err != nil {
			fmt.Fprintln(os.Stderr, "mcpgen:", err)
			os.Exit(1)
		}
		write(*catalog, src)
	}
}

// write writes src to path unless it holds exactly that already.
func write(path string, src []byte) {
	if old, err := os.ReadFile(path); err == nil && string(old) == string(src) {
		return
	}
	if err := os.WriteFile(path, src, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "mcpgen:", err)
		os.Exit(1)
	}
	fmt.Println("mcpgen: wrote", path)
}
