package config

import (
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

// MaskedString holds settings whose values never belong in logs.
type MaskedString string

func (MaskedString) String() string       { return redacted }
func (MaskedString) GoString() string     { return redacted }
func (MaskedString) LogValue() slog.Value { return slog.StringValue(redacted) }

type SMTPConfig struct {
	Addr     MaskedString  `mapstructure:"addr"`
	Mode     MaskedString  `mapstructure:"mode"`
	From     MaskedString  `mapstructure:"from"`
	Username MaskedString  `mapstructure:"username"`
	Password MaskedString  `mapstructure:"password"`
	Timeout  time.Duration `mapstructure:"timeout"`
}

func (c SMTPConfig) Sender() (*mail.SMTP, error) {
	var errs []error
	if c.Addr == "" {
		errs = append(errs, errors.New("smtp.addr (HOMEGANIZR_SMTP_ADDR) is required"))
	}
	if c.From == "" {
		errs = append(errs, errors.New("smtp.from (HOMEGANIZR_SMTP_FROM) is required"))
	}
	if c.Mode != MaskedString(mail.Mailpit) && c.Mode != MaskedString(mail.StartTLS) && c.Mode != MaskedString(mail.ImplicitTLS) {
		errs = append(errs, errors.New("smtp.mode (HOMEGANIZR_SMTP_MODE) is invalid"))
	}
	if c.Timeout <= 0 || c.Timeout > mail.MaxSendTime {
		errs = append(errs, errors.New("smtp.timeout (HOMEGANIZR_SMTP_TIMEOUT) must be positive and at most one minute"))
	}
	if (c.Username == "") != (c.Password == "") {
		errs = append(errs, errors.New("smtp.username and smtp.password (HOMEGANIZR_SMTP_USERNAME and HOMEGANIZR_SMTP_PASSWORD) must be set together"))
	}
	if len(errs) > 0 {
		return nil, errors.Join(errs...)
	}
	sender, err := mail.NewSMTP(mail.Config{
		Addr: string(c.Addr), Mode: mail.Mode(c.Mode), From: string(c.From),
		Username: string(c.Username), Password: string(c.Password), Timeout: c.Timeout,
	})
	if err != nil {
		return nil, fmt.Errorf("invalid smtp.addr, smtp.from, smtp.mode or SMTP credentials: %w", err)
	}
	return sender, nil
}

// PublicOrigin validates the public web address independently of the
// request's Host header. Insecure cookies and plaintext SMTP require a
// loopback HTTP origin, as used by the local development stack.
func (c Config) PublicOrigin() (string, error) {
	if c.PublicWebOrigin == "" {
		return "", errors.New("public-web-origin (HOMEGANIZR_PUBLIC_WEB_ORIGIN) is required")
	}
	origin, err := url.Parse(string(c.PublicWebOrigin))
	if err != nil || origin.Hostname() == "" || origin.User != nil ||
		(origin.Path != "" && origin.Path != "/") || origin.RawPath != "" ||
		origin.RawQuery != "" || origin.ForceQuery || strings.Contains(string(c.PublicWebOrigin), "#") {
		return "", errors.New("invalid public-web-origin (HOMEGANIZR_PUBLIC_WEB_ORIGIN)")
	}
	if port := origin.Port(); port != "" {
		if number, err := strconv.ParseUint(port, 10, 16); err != nil || number == 0 {
			return "", errors.New("invalid port in public-web-origin (HOMEGANIZR_PUBLIC_WEB_ORIGIN)")
		}
	}
	if strings.HasSuffix(origin.Host, ":") {
		return "", errors.New("missing port in public-web-origin (HOMEGANIZR_PUBLIC_WEB_ORIGIN)")
	}
	host := origin.Hostname()
	localHTTP := origin.Scheme == "http" && (host == "localhost" || net.ParseIP(host).IsLoopback())
	if origin.Scheme != "https" && !localHTTP {
		return "", errors.New("public-web-origin (HOMEGANIZR_PUBLIC_WEB_ORIGIN) must use HTTPS or loopback HTTP")
	}
	if !localHTTP {
		var errs []error
		if !c.Session.CookieSecure {
			errs = append(errs, errors.New("session.cookie-secure (HOMEGANIZR_SESSION_COOKIE_SECURE) may be disabled only with a loopback HTTP public-web-origin"))
		}
		if c.SMTP.Mode == MaskedString(mail.Mailpit) {
			errs = append(errs, errors.New("smtp.mode (HOMEGANIZR_SMTP_MODE) may use mailpit only with a loopback HTTP public-web-origin"))
		}
		if len(errs) > 0 {
			return "", errors.Join(errs...)
		}
	}
	return origin.Scheme + "://" + origin.Host, nil
}
