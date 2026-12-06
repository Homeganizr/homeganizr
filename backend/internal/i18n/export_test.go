package i18n

import (
	"io/fs"
	"testing"
	"testing/fstest"

	"github.com/stretchr/testify/require"
)

// UseCatalogues replaces the loaded catalogues until the test ends: the real
// embedded files, with the given files (by name, such as "fr.toml") read
// from dir instead. Tests that call it must not run in parallel.
func UseCatalogues(t *testing.T, dir fs.FS, names ...string) {
	t.Helper()
	files := fstest.MapFS{}
	entries, err := fs.ReadDir(locales, "locales")
	require.NoError(t, err)
	for _, e := range entries {
		buf, err := fs.ReadFile(locales, "locales/"+e.Name())
		require.NoError(t, err)
		files["locales/"+e.Name()] = &fstest.MapFile{Data: buf}
	}
	for _, name := range names {
		buf, err := fs.ReadFile(dir, name)
		require.NoError(t, err)
		files["locales/"+name] = &fstest.MapFile{Data: buf}
	}
	c, err := load(files)
	require.NoError(t, err)
	previous := loaded
	loaded = c
	t.Cleanup(func() { loaded = previous })
}
