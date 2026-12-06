// Command repogen keeps the storage, cache, query-metrics and query-log
// layers of every repository interface in step with the interface.
//
// Selection rule: every exported interface declared in the store package
// whose name ends in "Repository" is processed. Nothing else is.
//
// Run it from the backend directory (mise run generate does):
//
//	go run ./tools/repogen          write the generated files
//	go run ./tools/repogen -check   write nothing; fail if a storage stub remains
//
// See docs/architecture.md, "Repository layers and their generator".
package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"sort"
)

func main() {
	dir := flag.String("dir", "internal/store", "directory holding the store package and its postgres, cache, querymetrics and querylog subpackages")
	check := flag.Bool("check", false, "write nothing; exit non-zero and list every storage stub that remains")
	flag.Parse()

	res, err := Generate(*dir)
	if err != nil {
		fmt.Fprintln(os.Stderr, "repogen:", err)
		os.Exit(1)
	}

	if *check {
		for _, s := range res.Stubs {
			fmt.Fprintf(os.Stderr, "repogen: storage stub remains: %s\n", s)
		}
		if len(res.Stubs) > 0 {
			fmt.Fprintf(os.Stderr, "repogen: %d storage method(s) not implemented; write them by hand in %s\n",
				len(res.Stubs), filepath.Join(*dir, packagePostgres))
			os.Exit(1)
		}
		return
	}

	changed, err := res.Apply()
	if err != nil {
		fmt.Fprintln(os.Stderr, "repogen:", err)
		os.Exit(1)
	}
	sort.Strings(changed)
	for _, c := range changed {
		fmt.Println("repogen:", c)
	}
	for _, s := range res.Stubs {
		fmt.Fprintf(os.Stderr, "repogen: warning: storage stub: %s\n", s)
	}
}
