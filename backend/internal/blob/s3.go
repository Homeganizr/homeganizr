package blob

import (
	"bytes"
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/s3/types"
	"github.com/aws/smithy-go"
	smithyhttp "github.com/aws/smithy-go/transport/http"
)

// S3Config is an object store that speaks the S3 protocol.
type S3Config struct {
	// Endpoint is the store's address, such as https://objects.example.com.
	Endpoint string
	Region   string
	Bucket   string
	// AccessKeyID and SecretAccessKey are the only credentials used: none is
	// ever looked for in the environment, a file or the network.
	AccessKeyID, SecretAccessKey string
	// PathStyle puts the bucket in the path (endpoint/bucket) and not in the
	// host name (bucket.endpoint).
	PathStyle bool
}

const (
	// objectPrefix comes before every name, so that a bucket may hold other
	// things too.
	objectPrefix = "pictures/"
	contentType  = "image/jpeg"
	// callTime is how long one operation may take, tries included.
	callTime = 20 * time.Second
	tries    = 3
)

// S3 keeps the files in a bucket. It asks for no access list and makes no
// signed address: the files are as private as the bucket, and Check refuses a
// public one.
type S3 struct {
	client *s3.Client
	// stranger is a client without credentials, to check that it is refused.
	stranger *s3.Client
	bucket   *string
}

func NewS3(cfg S3Config) *S3 {
	options := s3.Options{
		Region:       cfg.Region,
		BaseEndpoint: aws.String(cfg.Endpoint),
		UsePathStyle: cfg.PathStyle,
		Credentials: aws.CredentialsProviderFunc(func(context.Context) (aws.Credentials, error) {
			return aws.Credentials{AccessKeyID: cfg.AccessKeyID, SecretAccessKey: cfg.SecretAccessKey}, nil
		}),
		HTTPClient: &http.Client{
			// A store that sends the request elsewhere is not the one the
			// operator named.
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
		RetryMaxAttempts: tries,
		// The checksums the SDK adds by default are unknown to many stores.
		RequestChecksumCalculation: aws.RequestChecksumCalculationWhenRequired,
		ResponseChecksumValidation: aws.ResponseChecksumValidationWhenRequired,
	}
	stranger := options.Copy()
	stranger.Credentials = aws.AnonymousCredentials{}
	stranger.RetryMaxAttempts = 1
	return &S3{client: s3.New(options), stranger: s3.New(stranger), bucket: aws.String(cfg.Bucket)}
}

func (s *S3) Put(ctx context.Context, name string, content []byte) error {
	if err := checkName(name); err != nil {
		return err
	}
	return s.put(ctx, objectPrefix+name, content)
}

func (s *S3) put(ctx context.Context, key string, content []byte) error {
	ctx, cancel := context.WithTimeout(ctx, callTime)
	defer cancel()
	_, err := s.client.PutObject(ctx, &s3.PutObjectInput{
		Bucket: s.bucket, Key: aws.String(key), Body: bytes.NewReader(content),
		ContentLength: aws.Int64(int64(len(content))), ContentType: aws.String(contentType),
	})
	return failure(ctx, "put", err)
}

func (s *S3) Get(ctx context.Context, name string) ([]byte, error) {
	if err := checkName(name); err != nil {
		return nil, err
	}
	return s.get(ctx, s.client, objectPrefix+name)
}

func (s *S3) get(ctx context.Context, client *s3.Client, key string) (content []byte, err error) {
	ctx, cancel := context.WithTimeout(ctx, callTime)
	defer cancel()
	object, err := client.GetObject(ctx, &s3.GetObjectInput{Bucket: s.bucket, Key: aws.String(key)})
	if err != nil {
		return nil, failure(ctx, "get", err)
	}
	content, err = readFile(object.Body)
	if err = errors.Join(err, object.Body.Close()); err != nil {
		if errors.Is(err, errTooLarge) {
			return nil, err
		}
		return nil, failure(ctx, "get", err)
	}
	return content, nil
}

func (s *S3) Delete(ctx context.Context, name string) error {
	if err := checkName(name); err != nil {
		return err
	}
	return s.erase(ctx, objectPrefix+name)
}

// erase deletes an object. In a bucket that keeps versions, deleting only
// hides the object behind a marker: the versions are then deleted one by one.
func (s *S3) erase(ctx context.Context, key string) error {
	ctx, cancel := context.WithTimeout(ctx, callTime)
	defer cancel()
	deleted, err := s.client.DeleteObject(ctx, &s3.DeleteObjectInput{Bucket: s.bucket, Key: aws.String(key)})
	if err = failure(ctx, "delete", err); err != nil {
		if errors.Is(err, ErrNotFound) {
			return nil
		}
		return err
	}
	if deleted.VersionId == nil && !aws.ToBool(deleted.DeleteMarker) {
		return nil
	}
	versions := s3.NewListObjectVersionsPaginator(s.client, &s3.ListObjectVersionsInput{Bucket: s.bucket, Prefix: aws.String(key)})
	for versions.HasMorePages() {
		page, err := versions.NextPage(ctx)
		if err != nil {
			return failure(ctx, "list_versions", err)
		}
		var old []*string
		for _, version := range page.Versions {
			if aws.ToString(version.Key) == key {
				old = append(old, version.VersionId)
			}
		}
		for _, marker := range page.DeleteMarkers {
			if aws.ToString(marker.Key) == key {
				old = append(old, marker.VersionId)
			}
		}
		for _, id := range old {
			_, err := s.client.DeleteObject(ctx, &s3.DeleteObjectInput{Bucket: s.bucket, Key: aws.String(key), VersionId: id})
			if err = failure(ctx, "delete_version", err); err != nil && !errors.Is(err, ErrNotFound) {
				return err
			}
		}
	}
	return nil
}

// Check writes an object, makes sure that it is refused without the
// credentials, and removes it.
func (s *S3) Check(ctx context.Context) error {
	// Each check has an object of its own: another server's check that erased a
	// shared one would make a public bucket answer that there is none.
	key := objectPrefix + probe + "-" + strings.ToLower(rand.Text())
	if err := s.put(ctx, key, []byte("homeganizr")); err != nil {
		if failed, ok := errors.AsType[*S3Error](err); ok && failed.refused() {
			return fmt.Errorf("%w: %w", ErrUnusable, err)
		}
		return err
	}
	_, public := s.get(ctx, s.stranger, key)
	if err := s.erase(ctx, key); err != nil {
		return err
	}
	if public == nil {
		return ErrPublic
	}
	if !private(public) {
		return fmt.Errorf("check that the picture bucket is private: %w", public)
	}
	return nil
}

// private reports whether a stranger's request failed because strangers are
// refused, and not because the store was in trouble or busy. Stores say it
// differently: 403, 401, 404, which hides that the object is there, and some
// 400, for a request without a signature. A redirect says nothing yet.
func private(err error) bool {
	if errors.Is(err, ErrNotFound) {
		return true
	}
	answer, ok := errors.AsType[*S3Error](err)
	return ok && answer.refused() && answer.Status >= 400
}

// S3Error is a failed call to the object store. It says what was asked, the
// HTTP status and the store's own error code, and nothing the store or the SDK
// wrote: such text can name the bucket, the address, the access key or the
// signature.
type S3Error struct {
	Operation string
	Status    int
	// Code is one of the protocol's well-known codes, or "other".
	Code string
}

func (e *S3Error) Error() string {
	return fmt.Sprintf("the object store failed to %s: status %d, code %s", e.Operation, e.Status, e.Code)
}

// refused reports whether the store answered that the request is wrong: the
// same one will not work later either.
func (e *S3Error) refused() bool {
	return e.Status >= 300 && e.Status < 500 && e.Status != http.StatusRequestTimeout && e.Status != http.StatusTooManyRequests
}

// knownCodes are the codes that tell an operator what to do. Any other text a
// store sends as a code is not repeated.
var knownCodes = map[string]bool{
	"AccessDenied": true, "AuthorizationHeaderMalformed": true, "InternalError": true, "InvalidAccessKeyId": true,
	"InvalidBucketName": true, "InvalidRequest": true, "NoSuchBucket": true, "NotImplemented": true,
	"PermanentRedirect": true, "QuotaExceeded": true, "RequestTimeTooSkewed": true, "RequestTimeout": true,
	"ServiceUnavailable": true, "SignatureDoesNotMatch": true, "SlowDown": true, "TemporaryRedirect": true,
}

// failure turns an error of the SDK into one of this package.
func failure(ctx context.Context, operation string, err error) error {
	if err == nil {
		return nil
	}
	if _, ok := errors.AsType[*types.NoSuchKey](err); ok {
		return ErrNotFound
	}
	failed := &S3Error{Operation: operation, Code: "unreachable"}
	if response, ok := errors.AsType[*smithyhttp.ResponseError](err); ok && response.HTTPStatusCode() != 0 {
		failed.Status, failed.Code = response.HTTPStatusCode(), "other"
	}
	if answer, ok := errors.AsType[smithy.APIError](err); ok && knownCodes[answer.ErrorCode()] {
		failed.Code = answer.ErrorCode()
	}
	if ctx.Err() != nil {
		return fmt.Errorf("%w: %w", failed, ctx.Err())
	}
	return failed
}
