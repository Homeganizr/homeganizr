// Package blobtest gives tests the two kinds of picture storage, and a look
// into each from outside the app's own code.
package blobtest

import (
	"context"
	"errors"
	"fmt"
	"math/rand/v2"
	"os"
	"slices"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/s3/types"

	"github.com/homeganizr/homeganizr/backend/internal/blob"
)

// Where the tests' object store is (compose.yaml's s3 service).
const (
	EnvEndpoint  = "HOMEGANIZR_TEST_S3_ENDPOINT"
	EnvAccessKey = "HOMEGANIZR_TEST_S3_ACCESS_KEY"
	EnvSecretKey = "HOMEGANIZR_TEST_S3_SECRET_KEY" //nolint:gosec // the name of a variable
	region       = "us-east-1"
)

// Kind is one kind of storage.
type Kind struct {
	Name string
	// Open makes a storage of its own for the test.
	Open func(t testing.TB) Opened
}

// Opened is a storage, and the names of everything it holds, hidden and
// unfinished files included.
type Opened struct {
	blob.Store
	Names func(t testing.TB) []string
}

// Kinds are the kinds of storage the app has. The S3 ones need the object
// store: without it they are skipped, or fail in CI.
func Kinds() []Kind {
	return []Kind{
		{Name: "disk", Open: Disk},
		{Name: "s3", Open: func(t testing.TB) Opened { return S3(t, false) }},
		{Name: "s3 with versions", Open: func(t testing.TB) Opened { return S3(t, true) }},
	}
}

// Disk is a folder of the test's own.
func Disk(t testing.TB) Opened {
	t.Helper()
	dir := t.TempDir()
	store, err := blob.NewDisk(dir)
	if err != nil {
		t.Fatal(err)
	}
	return Opened{Store: store, Names: func(t testing.TB) []string {
		t.Helper()
		entries, err := os.ReadDir(dir)
		if err != nil {
			t.Fatal(err)
		}
		var names []string
		for _, entry := range entries {
			names = append(names, entry.Name())
		}
		return names
	}}
}

// S3 is a bucket of the test's own, which keeps old versions or not.
func S3(t testing.TB, versions bool) Opened {
	t.Helper()
	cfg := Bucket(t, versions)
	client := admin(cfg)
	return Opened{Store: blob.NewS3(cfg), Names: func(t testing.TB) []string {
		t.Helper()
		var names []string
		if !versions {
			page, err := client.ListObjectsV2(t.Context(), &s3.ListObjectsV2Input{Bucket: aws.String(cfg.Bucket)})
			if err != nil {
				t.Fatal(err)
			}
			for _, object := range page.Contents {
				names = append(names, aws.ToString(object.Key))
			}
			return names
		}
		page, err := client.ListObjectVersions(t.Context(), &s3.ListObjectVersionsInput{Bucket: aws.String(cfg.Bucket)})
		if err != nil {
			t.Fatal(err)
		}
		for _, version := range page.Versions {
			names = append(names, aws.ToString(version.Key))
		}
		for _, marker := range page.DeleteMarkers {
			names = append(names, aws.ToString(marker.Key)+" (marker)")
		}
		return slices.Compact(names)
	}}
}

// Bucket makes a bucket and returns how to reach it.
func Bucket(t testing.TB, versions bool) blob.S3Config {
	t.Helper()
	endpoint := os.Getenv(EnvEndpoint)
	if endpoint == "" {
		unavailable(t, "%s is not set: run mise run db:up", EnvEndpoint)
	}
	cfg := blob.S3Config{
		Endpoint: endpoint, Region: region, Bucket: fmt.Sprintf("homeganizr-test-%016x", rand.Uint64()), //nolint:gosec // a name, not a secret
		AccessKeyID: os.Getenv(EnvAccessKey), SecretAccessKey: os.Getenv(EnvSecretKey), PathStyle: true,
	}
	client := admin(cfg)
	if _, err := client.CreateBucket(t.Context(), &s3.CreateBucketInput{Bucket: aws.String(cfg.Bucket)}); err != nil {
		unavailable(t, "make a bucket: %v", err)
	}
	if versions {
		if _, err := client.PutBucketVersioning(t.Context(), &s3.PutBucketVersioningInput{
			Bucket:                  aws.String(cfg.Bucket),
			VersioningConfiguration: &types.VersioningConfiguration{Status: types.BucketVersioningStatusEnabled},
		}); err != nil {
			t.Fatal(err)
		}
	}
	return cfg
}

// OpenToAll lets anyone read the bucket.
func OpenToAll(t testing.TB, cfg blob.S3Config) {
	t.Helper()
	policy := `{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::` + cfg.Bucket + `/*"}]}`
	if _, err := admin(cfg).PutBucketPolicy(t.Context(), &s3.PutBucketPolicyInput{Bucket: aws.String(cfg.Bucket), Policy: aws.String(policy)}); err != nil {
		t.Fatal(err)
	}
}

func admin(cfg blob.S3Config) *s3.Client {
	return s3.New(s3.Options{
		Region: cfg.Region, BaseEndpoint: aws.String(cfg.Endpoint), UsePathStyle: true,
		Credentials: aws.CredentialsProviderFunc(func(context.Context) (aws.Credentials, error) {
			return aws.Credentials{AccessKeyID: cfg.AccessKeyID, SecretAccessKey: cfg.SecretAccessKey}, nil
		}),
	})
}

// unavailable skips a test that needs the object store, except in CI, where it
// must be there.
func unavailable(t testing.TB, format string, args ...any) {
	t.Helper()
	if os.Getenv("CI") == "true" {
		t.Fatalf("CI requires the object store: "+format, args...)
	}
	t.Skipf(format, args...)
}

// ErrBroken is what a Faulty storage answers.
var ErrBroken = errors.New("the storage of the test is broken")

// Faulty is a storage whose calls can be made to fail.
type Faulty struct {
	blob.Store
	FailPut, FailGet, FailDelete atomic.Bool
	mu                           sync.Mutex
	put                          []string
}

// Put fails after the file was written: the answer of a store can be lost.
func (f *Faulty) Put(ctx context.Context, name string, content []byte) error {
	f.mu.Lock()
	f.put = append(f.put, name)
	f.mu.Unlock()
	if err := f.Store.Put(ctx, name, content); err != nil {
		return err
	}
	if f.FailPut.Load() {
		return ErrBroken
	}
	return nil
}

func (f *Faulty) Get(ctx context.Context, name string) ([]byte, error) {
	if f.FailGet.Load() {
		return nil, ErrBroken
	}
	return f.Store.Get(ctx, name)
}

func (f *Faulty) Delete(ctx context.Context, name string) error {
	if f.FailDelete.Load() {
		return ErrBroken
	}
	return f.Store.Delete(ctx, name)
}

// Written are the names every Put was given, in order.
func (f *Faulty) Written() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return slices.Clone(f.put)
}
