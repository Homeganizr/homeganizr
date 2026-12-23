package main

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
)

// objectStore answers as an object store does, to a request with credentials
// and to one without.
type objectStore struct {
	mu             sync.Mutex
	with, stranger int
	written        []string
}

func (o *objectStore) set(with, stranger int) {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.with, o.stranger = with, stranger
}

func (o *objectStore) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	o.mu.Lock()
	defer o.mu.Unlock()
	status := o.with
	if r.Header.Get("Authorization") == "" {
		status = o.stranger
	}
	if r.Method == http.MethodPut && status == http.StatusOK {
		o.written = append(o.written, r.URL.Path)
	}
	w.WriteHeader(status)
}

// The server starts without its object store, and must not then write to one
// it could not check.
func TestNothingIsWrittenToAStoreThatWasNeverChecked(t *testing.T) {
	t.Parallel()
	objects := &objectStore{with: http.StatusNotImplemented, stranger: http.StatusNotImplemented}
	server := httptest.NewServer(objects)
	t.Cleanup(server.Close)
	ctx, logs := logtest.Context(t, t.Context())
	cfg := config.PicturesConfig{Storage: config.PicturesInS3}
	cfg.S3.Region, cfg.S3.Bucket, cfg.S3.PathStyle = "us-east-1", "bucket", true
	cfg.S3.Endpoint, cfg.S3.AccessKeyID, cfg.S3.SecretAccessKey = config.MaskedString(server.URL), "key", "secret"

	files, err := openPictures(ctx, cfg)
	require.NoError(t, err)
	require.Len(t, logs.Find("the picture storage does not answer: pictures cannot be shown or added until it does"), 1)
	const key = "aaaa0000bbbb1111aaaa0000bbbb1111"
	name := blob.Name(key, blob.Large)
	put := func() error { return files.Put(ctx, name, []byte("x")) }
	require.Error(t, put())

	objects.set(http.StatusOK, http.StatusOK) // it is back, and anyone can read it
	require.Eventually(t, func() bool { return errors.Is(put(), blob.ErrPublic) }, 5*time.Second, 50*time.Millisecond)
	_, err = files.Get(ctx, name)
	require.NoError(t, err, "what is there can be read and erased")
	require.NoError(t, files.Delete(ctx, name))
	assert.NotContains(t, objects.written, "/bucket/pictures/"+name)

	objects.set(http.StatusOK, http.StatusForbidden)
	require.Eventually(t, func() bool { return put() == nil }, 5*time.Second, 50*time.Millisecond)
	assert.Equal(t, "/bucket/pictures/"+name, objects.written[len(objects.written)-1])
	probes := len(objects.written)
	require.NoError(t, put())
	assert.Len(t, objects.written, probes+1, "checked once")
}
