package config

import (
	"errors"
	"net/url"
	"time"

	"github.com/spf13/pflag"

	"github.com/homeganizr/homeganizr/backend/internal/blob"
)

// Where pictures can be kept (pictures.storage).
const (
	PicturesOnDisk = "disk"
	PicturesInS3   = "s3"
)

// PicturesConfig is where the pictures of places and items are kept, and how
// many a household and a member may send.
type PicturesConfig struct {
	// Storage is PicturesOnDisk or PicturesInS3.
	Storage string `mapstructure:"storage"`
	// Dir is the folder of PicturesOnDisk.
	Dir string `mapstructure:"dir"`
	// MaxPerHousehold is the most pictures a household can have.
	MaxPerHousehold int `mapstructure:"max-per-household"`
	// UploadRatePerMinute pictures a minute one member may send, after an
	// UploadBurst at once.
	UploadRatePerMinute int              `mapstructure:"upload-rate-per-minute"`
	UploadBurst         int              `mapstructure:"upload-burst"`
	S3                  PicturesS3Config `mapstructure:"s3"`
}

// PicturesS3Config is the object store of PicturesInS3: any that speaks the S3
// protocol.
type PicturesS3Config struct {
	Endpoint        MaskedString `mapstructure:"endpoint"`
	Region          string       `mapstructure:"region"`
	Bucket          string       `mapstructure:"bucket"`
	AccessKeyID     MaskedString `mapstructure:"access-key-id"`
	SecretAccessKey MaskedString `mapstructure:"secret-access-key"`
	PathStyle       bool         `mapstructure:"path-style"`
}

func addPictureFlags(fs *pflag.FlagSet) {
	fs.Duration("http.upload-timeout", 3*time.Minute, "time allowed for a request that brings a picture, however slow the connection, before it is refused")
	fs.String("pictures.storage", PicturesOnDisk, "where pictures are kept: disk (pictures.dir) or s3 (an object store that speaks the S3 protocol)")
	fs.String("pictures.dir", "data/pictures", "folder that holds the pictures when pictures.storage is disk")
	fs.Int("pictures.max-per-household", 5000, "most pictures one household can have")
	fs.Int("pictures.upload-rate-per-minute", 10, "pictures a member may send per minute, after a burst")
	fs.Int("pictures.upload-burst", 10, "pictures a member may send at once")
	fs.String("pictures.s3.endpoint", "", "address of the object store (https://host)")
	fs.String("pictures.s3.region", "us-east-1", "region of the object store; stores without regions accept the default")
	fs.String("pictures.s3.bucket", "", "bucket that holds the pictures; it must exist and be private")
	fs.String("pictures.s3.access-key-id", "", "access key of the object store")
	fs.String("pictures.s3.secret-access-key", "", "secret key of the object store")
	fs.Bool("pictures.s3.path-style", true, "put the bucket in the path of the object store's address (off: in the host name)")
}

// Store opens the picture storage the settings name.
func (c PicturesConfig) Store() (blob.Store, error) {
	if err := c.validate(); err != nil {
		return nil, err
	}
	if c.Storage == PicturesOnDisk {
		return blob.NewDisk(c.Dir)
	}
	return blob.NewS3(blob.S3Config{
		Endpoint: string(c.S3.Endpoint), Region: c.S3.Region, Bucket: c.S3.Bucket,
		AccessKeyID: string(c.S3.AccessKeyID), SecretAccessKey: string(c.S3.SecretAccessKey), PathStyle: c.S3.PathStyle,
	}), nil
}

// PlainEndpoint reports whether pictures travel to the object store without
// encryption.
func (c PicturesConfig) PlainEndpoint() bool {
	u, err := url.Parse(string(c.S3.Endpoint))
	return c.Storage == PicturesInS3 && err == nil && u.Scheme == "http"
}

// validate never quotes a value: an address can hold a password.
func (c PicturesConfig) validate() error {
	switch c.Storage {
	case PicturesOnDisk:
		if c.Dir == "" {
			return errors.New("pictures.dir (HOMEGANIZR_PICTURES_DIR) is required when pictures.storage is disk")
		}
		return nil
	case PicturesInS3:
	default:
		return errors.New("pictures.storage (HOMEGANIZR_PICTURES_STORAGE) must be disk or s3")
	}
	var errs []error
	u, err := url.Parse(string(c.S3.Endpoint))
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		errs = append(errs, errors.New("pictures.s3.endpoint (HOMEGANIZR_PICTURES_S3_ENDPOINT) must be the object store's address, https://host, with no user, query or fragment"))
	}
	if c.S3.Region == "" || c.S3.Bucket == "" {
		errs = append(errs, errors.New("pictures.s3.region and pictures.s3.bucket (HOMEGANIZR_PICTURES_S3_REGION and HOMEGANIZR_PICTURES_S3_BUCKET) are required when pictures.storage is s3"))
	}
	if c.S3.AccessKeyID == "" || c.S3.SecretAccessKey == "" {
		errs = append(errs, errors.New("pictures.s3.access-key-id and pictures.s3.secret-access-key (HOMEGANIZR_PICTURES_S3_ACCESS_KEY_ID and HOMEGANIZR_PICTURES_S3_SECRET_ACCESS_KEY) are required when pictures.storage is s3"))
	}
	return errors.Join(errs...)
}
