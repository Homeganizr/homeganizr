// Package config is the only place that reads flags, environment variables and
// config files. Everything else receives the typed Config explicitly.
//
// Precedence, highest first: flags, environment variables (prefix HOMEGANIZR_,
// dots and dashes become underscores), config file, defaults.
package config

import (
	"errors"
	"fmt"
	"strings"

	"github.com/spf13/pflag"
	"github.com/spf13/viper"
)

const envPrefix = "HOMEGANIZR"

// Config is the validated application configuration.
type Config struct {
	Addr        string `mapstructure:"addr"`
	DatabaseURL string `mapstructure:"database-url"`
	// ValkeyURL is read but not used yet; the cache is a pass-through.
	ValkeyURL  string           `mapstructure:"valkey-url"`
	Repository RepositoryConfig `mapstructure:"repository"`
}

type RepositoryConfig struct {
	Cache   Switch `mapstructure:"cache"`
	Metrics Switch `mapstructure:"metrics"`
}

type Switch struct {
	Enabled bool `mapstructure:"enabled"`
}

// Validate checks the configuration at startup.
func (c Config) Validate() error {
	var errs []error
	if c.Addr == "" {
		errs = append(errs, errors.New("addr must not be empty"))
	}
	if c.DatabaseURL == "" {
		errs = append(errs, errors.New("database-url is required (flag --database-url or HOMEGANIZR_DATABASE_URL)"))
	}
	return errors.Join(errs...)
}

// AddFlags registers every configuration flag, plus --config, on fs.
func AddFlags(fs *pflag.FlagSet) {
	fs.String("config", "", "path to an optional config file (yaml, toml or json)")
	fs.String("addr", ":8080", "HTTP listen address")
	fs.String("database-url", "", "PostgreSQL connection URL")
	fs.String("valkey-url", "", "Valkey connection URL (unused for now)")
	fs.Bool("repository.cache.enabled", true, "wrap repositories with the cache layer")
	fs.Bool("repository.metrics.enabled", true, "record repository call metrics")
}

// Load builds the configuration from fs (flags), the environment and the
// optional config file, then validates it.
func Load(fs *pflag.FlagSet) (Config, error) {
	v := viper.New()
	v.SetEnvPrefix(envPrefix)
	v.SetEnvKeyReplacer(strings.NewReplacer(".", "_", "-", "_"))
	v.AutomaticEnv()

	// Every key must be known so that environment variables reach Unmarshal.
	// Flag defaults serve as the defaults.
	if err := v.BindPFlags(fs); err != nil {
		return Config{}, fmt.Errorf("bind flags: %w", err)
	}

	if path := v.GetString("config"); path != "" {
		v.SetConfigFile(path)
		if err := v.ReadInConfig(); err != nil {
			return Config{}, fmt.Errorf("read config file: %w", err)
		}
	}

	var c Config
	if err := v.Unmarshal(&c); err != nil {
		return Config{}, fmt.Errorf("decode config: %w", err)
	}
	if err := c.Validate(); err != nil {
		return Config{}, fmt.Errorf("invalid configuration: %w", err)
	}
	return c, nil
}
