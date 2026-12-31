// Package oauthclient knows the assistants (OAuth clients) that ask to be
// connected: how one is named by its client_id, which addresses it may be sent
// back to, and how its description is read from the web.
//
// The server keeps no list of them. A client_id is one of two things:
//
//   - The https address of a JSON document that describes the client (Client ID
//     Metadata Documents), read by Fetcher. The document comes from that
//     address, so its host is known for sure.
//   - The description itself, encoded (RFC 7591, appendix A.5.2, "Stateless
//     Client Registration"). This is what the registration endpoint hands out,
//     and nothing is stored for it. It is not signed: anybody may register
//     anything, so an id made by hand gives nobody anything that a registration
//     would not. Nothing in it can be believed, and the approval page says so.
package oauthclient

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"net"
	"net/netip"
	"net/url"
	"slices"
	"strings"
)

const (
	// MaxIDBytes is the longest client_id.
	MaxIDBytes = 2048
	// MaxRedirectBytes is the longest address a client is sent back to.
	MaxRedirectBytes = 1024
	// maxRedirects is how many such addresses a client has at most.
	maxRedirects = 10

	registeredPrefix = "hgc_"
)

// Why a client, or an address to send it back to, is refused.
var (
	ErrUnknownClient = errors.New("the client_id is not one of this server")
	ErrRedirect      = errors.New("a redirect_uri is neither https nor http on this computer (localhost, 127.0.0.1, [::1])")
	ErrNoRedirect    = errors.New("the client names no redirect_uri, or too many")
	ErrTooLong       = errors.New("the client's description is too long")
)

// Client is an assistant that asks to be connected.
type Client struct {
	ID string
	// Name is what it calls itself: a text from a stranger, not cleaned.
	Name string
	// Site is the host its description was read from, "" for a client that
	// described itself.
	Site string
	// Redirects are the addresses it may be sent back to.
	Redirects []string
}

// description is a registered client as its id carries it.
type description struct {
	Name      string   `json:"n,omitempty"`
	Redirects []string `json:"r"`
}

// Register returns the client with the name and the addresses, and its id.
func Register(name string, redirects []string) (Client, error) {
	if len(redirects) == 0 || len(redirects) > maxRedirects {
		return Client{}, ErrNoRedirect
	}
	for _, r := range redirects {
		if !ValidRedirect(r) {
			return Client{}, ErrRedirect
		}
	}
	text, err := json.Marshal(description{Name: name, Redirects: redirects})
	if err != nil {
		return Client{}, err
	}
	id := registeredPrefix + base64.RawURLEncoding.EncodeToString(text)
	if len(id) > MaxIDBytes {
		return Client{}, ErrTooLong
	}
	return Client{ID: id, Name: name, Redirects: redirects}, nil
}

// Registered reads the client that an id made by Register describes.
func Registered(id string) (Client, error) {
	encoded, ok := strings.CutPrefix(id, registeredPrefix)
	if !ok || len(id) > MaxIDBytes {
		return Client{}, ErrUnknownClient
	}
	text, err := base64.RawURLEncoding.Strict().DecodeString(encoded)
	if err != nil {
		return Client{}, ErrUnknownClient
	}
	var d description
	if err := json.Unmarshal(text, &d); err != nil {
		return Client{}, ErrUnknownClient
	}
	c, err := Register(d.Name, d.Redirects)
	// One description has one id.
	if err != nil || c.ID != id {
		return Client{}, ErrUnknownClient
	}
	return c, nil
}

// Address returns the host of a client_id that is the address of a document,
// and whether it is one that this server reads: https on the usual port, a host
// name with a dot (never an IP address), a path without dot segments, and no
// fragment, user or password.
func Address(id string) (host string, ok bool) {
	if len(id) > MaxIDBytes || !printable(id) || !strings.HasPrefix(id, "https://") {
		return "", false
	}
	u, err := url.Parse(id)
	if err != nil || u.User != nil || strings.Contains(id, "#") || (u.Port() != "" && u.Port() != "443") {
		return "", false
	}
	host = strings.ToLower(u.Hostname())
	if !plainHost(id, u) {
		return "", false
	}
	if _, err := netip.ParseAddr(host); err == nil || !strings.Contains(strings.Trim(host, "."), ".") || len(host) > 253 {
		return "", false
	}
	path := strings.ToLower(u.EscapedPath())
	if len(path) < 2 || strings.Contains(path, "%2e") {
		return "", false
	}
	if segments := strings.Split(path, "/"); slices.Contains(segments, ".") || slices.Contains(segments, "..") {
		return "", false
	}
	return host, true
}

// ValidRedirect tells whether a client may name the address to be sent back to:
// https, or http on the member's own computer, without a fragment, user or
// password. An app's own scheme (cursor://) is not one: the specification of MCP
// allows none.
func ValidRedirect(address string) bool {
	if address == "" || len(address) > MaxRedirectBytes || !printable(address) || strings.Contains(address, "#") {
		return false
	}
	u, err := url.Parse(address)
	if err != nil || u.User != nil || u.Opaque != "" || !plainHost(address, u) {
		return false
	}
	return u.Scheme == "https" || (u.Scheme == "http" && loopback(u.Hostname()))
}

// plainHost tells whether the host of the address is written as a name server
// knows it, in ASCII letters, digits, dots and hyphens, or is an IPv6 address.
// url.Parse decodes a %-escape in a host, and a member could then be shown a
// letter of another alphabet that looks like the one of a site they know. An
// international name comes as "xn--...", and is shown so.
func plainHost(address string, u *url.URL) bool {
	_, rest, _ := strings.Cut(address, "://")
	if end := strings.IndexAny(rest, "/?"); end >= 0 {
		rest = rest[:end]
	}
	host := u.Hostname()
	if host == "" || strings.Contains(rest, "%") {
		return false
	}
	if strings.HasPrefix(rest, "[") {
		ip, err := netip.ParseAddr(host)
		return err == nil && ip.Is6()
	}
	return !strings.ContainsFunc(host, func(r rune) bool {
		return (r < 'a' || r > 'z') && (r < 'A' || r > 'Z') && (r < '0' || r > '9') && r != '.' && r != '-'
	})
}

// OnThisComputer tells whether the address is on the member's own computer:
// any program there can be the one that listens.
func OnThisComputer(address string) bool {
	u, err := url.Parse(address)
	return err == nil && loopback(u.Hostname())
}

func loopback(host string) bool {
	return host == "localhost" || host == "127.0.0.1" || host == "::1"
}

// Allows tells whether the client may be sent back to the address: it is, letter
// for letter, one of those it named. On the member's own computer the port is
// left out of the comparison (RFC 8252, section 7.3): a program there takes
// whichever port is free.
func (c Client) Allows(address string) bool {
	if !ValidRedirect(address) {
		return false
	}
	return slices.ContainsFunc(c.Redirects, func(named string) bool {
		return named == address || (ValidRedirect(named) && withoutPort(named) != "" && withoutPort(named) == withoutPort(address))
	})
}

// withoutPort is an http address on this computer without its port, or "" for
// any other.
func withoutPort(address string) string {
	u, err := url.Parse(address)
	if err != nil || u.Scheme != "http" || !loopback(u.Hostname()) {
		return ""
	}
	rest := strings.TrimPrefix(address, "http://"+u.Host)
	if rest == address {
		return ""
	}
	return net.JoinHostPort(u.Hostname(), "") + rest
}

// printable tells whether the text is made of visible ASCII characters only, and
// of none that browsers and servers read differently.
func printable(s string) bool {
	return !strings.ContainsFunc(s, func(r rune) bool { return r <= ' ' || r > '~' || r == '\\' || r == '"' || r == '<' || r == '>' })
}
