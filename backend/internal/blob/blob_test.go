package blob_test

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/blob/blobtest"
)

const key = "aaaa0000bbbb1111aaaa0000bbbb1111"

// Every kind of storage passes the same tests.
func TestEveryStorageKeepsReplacesAndErases(t *testing.T) {
	t.Parallel()
	for _, kind := range blobtest.Kinds() {
		t.Run(kind.Name, func(t *testing.T) {
			t.Parallel()
			store := kind.Open(t)
			ctx := t.Context()
			require.NoError(t, store.Check(ctx))
			assert.Empty(t, store.Names(t), "the check leaves nothing")

			large, small := blob.Name(key, blob.Large), blob.Name(key, blob.Small)
			_, err := store.Get(ctx, large)
			require.ErrorIs(t, err, blob.ErrNotFound)
			require.NoError(t, store.Delete(ctx, large), "nothing to erase is no error")
			assert.Empty(t, store.Names(t))

			first := bytes.Repeat([]byte{0xff, 0xd8, 0, 1}, 300_000)
			require.NoError(t, store.Put(ctx, large, first))
			require.NoError(t, store.Put(ctx, small, []byte("small")))
			got, err := store.Get(ctx, large)
			require.NoError(t, err)
			assert.True(t, bytes.Equal(first, got))

			require.NoError(t, store.Put(ctx, large, []byte("second")))
			got, err = store.Get(ctx, large)
			require.NoError(t, err)
			assert.Equal(t, "second", string(got))

			require.NoError(t, store.Delete(ctx, large))
			_, err = store.Get(ctx, large)
			require.ErrorIs(t, err, blob.ErrNotFound)
			got, err = store.Get(ctx, small)
			require.NoError(t, err)
			assert.Equal(t, "small", string(got), "the other copy stays")
			require.NoError(t, store.Delete(ctx, small))
			require.NoError(t, store.Delete(ctx, small))
			assert.Empty(t, store.Names(t), "nothing is left, no old version either")
		})
	}
}

func TestEveryStorageRefusesAnyOtherName(t *testing.T) {
	t.Parallel()
	for _, kind := range blobtest.Kinds() {
		t.Run(kind.Name, func(t *testing.T) {
			t.Parallel()
			store := kind.Open(t)
			for _, name := range []string{
				"", ".", "..", "../" + blob.Name(key, blob.Large), "/etc/passwd", key, key + ".jpg",
				strings.ToUpper(blob.Name(key, blob.Large)), blob.Name(key[1:], blob.Large), blob.Name(key, "huge"),
				blob.Name(key, blob.Large) + "\n", blob.Name(key, blob.Large) + "/x",
			} {
				require.ErrorIs(t, store.Put(t.Context(), name, []byte("x")), blob.ErrBadName, "%q", name)
				_, err := store.Get(t.Context(), name)
				require.ErrorIs(t, err, blob.ErrBadName, "%q", name)
				require.ErrorIs(t, store.Delete(t.Context(), name), blob.ErrBadName, "%q", name)
			}
			assert.Empty(t, store.Names(t))
		})
	}
}

func TestAnUnfinishedFileIsErasedWithItsName(t *testing.T) {
	t.Parallel()
	dir := t.TempDir()
	store, err := blob.NewDisk(dir)
	require.NoError(t, err)
	name := blob.Name(key, blob.Large)
	require.NoError(t, os.WriteFile(filepath.Join(dir, name+".tmp"), []byte("half"), 0o600))
	require.NoError(t, store.Delete(t.Context(), name))
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	assert.Empty(t, entries)
}

func TestAFolderThatCannotBeWrittenIsRefused(t *testing.T) {
	t.Parallel()
	if os.Geteuid() == 0 {
		t.Skip("root writes everywhere")
	}
	dir := t.TempDir()
	store, err := blob.NewDisk(dir)
	require.NoError(t, err)
	require.NoError(t, os.Chmod(dir, 0o500))       //nolint:gosec // a folder, read-only for the test
	t.Cleanup(func() { _ = os.Chmod(dir, 0o700) }) //nolint:gosec // so that it can be removed
	require.ErrorIs(t, store.Check(t.Context()), blob.ErrUnusable)

	_, err = blob.NewDisk(filepath.Join(dir, "inside"))
	require.ErrorIs(t, err, blob.ErrUnusable)
}

// A link put in the folder does not lead out of it.
func TestALinkDoesNotLeaveTheFolder(t *testing.T) {
	t.Parallel()
	outside := filepath.Join(t.TempDir(), "secret")
	require.NoError(t, os.WriteFile(outside, []byte("secret"), 0o600))
	dir := t.TempDir()
	require.NoError(t, os.Symlink(outside, filepath.Join(dir, blob.Name(key, blob.Large))))
	store, err := blob.NewDisk(dir)
	require.NoError(t, err)
	_, err = store.Get(t.Context(), blob.Name(key, blob.Large))
	require.Error(t, err)
}

func TestAPublicBucketIsRefused(t *testing.T) {
	t.Parallel()
	cfg := blobtest.Bucket(t, false)
	blobtest.OpenToAll(t, cfg)
	require.ErrorIs(t, blob.NewS3(cfg).Check(t.Context()), blob.ErrPublic)
}

// Only a refusal shows that a bucket is private: a store in trouble, or one
// that asks to slow down, said nothing about it.
func TestOnlyARefusalShowsThatABucketIsPrivate(t *testing.T) {
	t.Parallel()
	for status, private := range map[int]bool{
		http.StatusBadRequest: true, http.StatusUnauthorized: true, http.StatusForbidden: true, http.StatusNotFound: true,
		http.StatusRequestTimeout: false, http.StatusTooManyRequests: false, http.StatusInternalServerError: false,
		http.StatusServiceUnavailable: false, http.StatusTemporaryRedirect: false,
	} {
		t.Run(http.StatusText(status), func(t *testing.T) {
			t.Parallel()
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Header.Get("Authorization") == "" {
					w.WriteHeader(status)
					if status == http.StatusNotFound {
						_, _ = w.Write([]byte(`<Error><Code>NoSuchKey</Code></Error>`))
					}
				}
			}))
			t.Cleanup(server.Close)
			err := blob.NewS3(blob.S3Config{Endpoint: server.URL, Region: "us-east-1", Bucket: "bucket", AccessKeyID: "key", SecretAccessKey: "secret", PathStyle: true}).Check(t.Context())
			if private {
				require.NoError(t, err)
				return
			}
			require.Error(t, err)
			require.NotErrorIs(t, err, blob.ErrUnusable, "it may pass later")
		})
	}
}

// Servers that start together must not answer for each other's objects.
func TestEachCheckHasAnObjectOfItsOwn(t *testing.T) {
	t.Parallel()
	written := make(chan string, 2)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPut {
			written <- r.URL.Path
		}
		if r.Header.Get("Authorization") == "" {
			w.WriteHeader(http.StatusForbidden)
		}
	}))
	t.Cleanup(server.Close)
	store := blob.NewS3(blob.S3Config{Endpoint: server.URL, Region: "us-east-1", Bucket: "bucket", AccessKeyID: "key", SecretAccessKey: "secret", PathStyle: true})
	require.NoError(t, store.Check(t.Context()))
	require.NoError(t, store.Check(t.Context()))
	assert.NotEqual(t, <-written, <-written)
}

// What the store and the SDK say can name the address, the bucket and the
// key: none of it is repeated.
func TestAFailureSaysNothingOfTheStore(t *testing.T) {
	t.Parallel()
	refusing := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = w.Write([]byte(`<Error><Code>AccessDenied</Code><Message>` + r.Header.Get("Authorization") + ` for private-bucket</Message></Error>`))
	}))
	t.Cleanup(refusing.Close)
	odd := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`<Error><Code>private-bucket</Code></Error>`))
	}))
	t.Cleanup(odd.Close)
	moved := httptest.NewServer(http.RedirectHandler(refusing.URL+"/elsewhere", http.StatusTemporaryRedirect))
	t.Cleanup(moved.Close)

	for name, test := range map[string]struct{ endpoint, want string }{
		"refused":     {refusing.URL, "the object store failed to get: status 403, code AccessDenied"},
		"odd code":    {odd.URL, "the object store failed to get: status 400, code other"},
		"moved":       {moved.URL, "the object store failed to get: status 307, code TemporaryRedirect"},
		"unreachable": {"http://127.0.0.1:1", "the object store failed to get: status 0, code unreachable"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			store := blob.NewS3(blob.S3Config{
				Endpoint: test.endpoint, Region: "us-east-1", Bucket: "private-bucket",
				AccessKeyID: "PRIVATEKEYID", SecretAccessKey: "private-secret", PathStyle: true,
			})
			_, err := store.Get(t.Context(), blob.Name(key, blob.Large))
			require.EqualError(t, err, test.want)
			require.Error(t, store.Check(t.Context()))
		})
	}
}

func TestAGivenUpCallSaysSo(t *testing.T) {
	t.Parallel()
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	for _, kind := range blobtest.Kinds() {
		store := kind.Open(t)
		require.ErrorIs(t, store.Put(ctx, blob.Name(key, blob.Large), []byte("x")), context.Canceled, kind.Name)
	}
}
