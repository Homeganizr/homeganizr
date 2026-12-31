package oauthclient

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"net/netip"
	"slices"
	"strings"
	"syscall"
	"time"
)

const (
	// fetchTimeout is the longest a description may take, from the first
	// lookup to its last byte: a person waits for the page.
	fetchTimeout = 5 * time.Second
	// maxDocumentBytes is the longest description. The draft recommends 5 KB.
	maxDocumentBytes = 10 << 10
)

// Why a description cannot be used.
var (
	ErrUnreadable = errors.New("the client's description could not be read")
	ErrDocument   = errors.New("the client's description does not fit its client_id, or lacks a name or a redirect_uri")
	ErrClientAuth = errors.New("the client's description asks for a way to prove who it is that this server does not have")

	errNotPublic = errors.New("the address is not one of the public internet")
)

// Fetcher reads the descriptions of clients from the web.
//
// The address comes from a stranger and the server often runs inside a home, so
// the request can reach the public internet only: the IP address is checked when
// the connection is made, after the name was looked up, so no answer of a name
// server gets round it. It uses no proxy, follows no redirect, sends nothing that
// says who asks, and gives up early.
type Fetcher struct {
	client *http.Client
}

// NewFetcher returns the fetcher of a server.
func NewFetcher() *Fetcher {
	dialer := &net.Dialer{Timeout: fetchTimeout, Control: publicOnly}
	return newFetcher(&http.Transport{
		DialContext:            dialer.DialContext,
		DisableKeepAlives:      true,
		TLSHandshakeTimeout:    fetchTimeout,
		MaxResponseHeaderBytes: 16 << 10,
	})
}

func newFetcher(transport http.RoundTripper) *Fetcher {
	return &Fetcher{client: &http.Client{
		Transport:     transport,
		Timeout:       fetchTimeout,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

// document is the part of a description that the server reads.
type document struct {
	ClientID      string   `json:"client_id"`
	ClientName    string   `json:"client_name"`
	RedirectURIs  []string `json:"redirect_uris"`
	GrantTypes    []string `json:"grant_types"`
	ResponseTypes []string `json:"response_types"`
	AuthMethod    string   `json:"token_endpoint_auth_method"`
	ClientSecret  any      `json:"client_secret"`
}

// Fetch reads the description at the address that the client_id is.
// ErrUnknownClient for an id that is not such an address.
func (f *Fetcher) Fetch(ctx context.Context, id string) (Client, error) {
	host, ok := Address(id)
	if !ok {
		return Client{}, ErrUnknownClient
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, id, nil)
	if err != nil {
		return Client{}, ErrUnknownClient
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "Homeganizr")
	res, err := f.client.Do(req)
	if err != nil {
		return Client{}, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode != http.StatusOK || !isJSON(res.Header.Get("Content-Type")) {
		return Client{}, ErrUnreadable
	}
	text, err := io.ReadAll(io.LimitReader(res.Body, maxDocumentBytes+1))
	if err != nil {
		return Client{}, fmt.Errorf("%w: %w", ErrUnreadable, err)
	}
	if len(text) > maxDocumentBytes {
		return Client{}, ErrDocument
	}
	return read(id, host, text)
}

func read(id, host string, text []byte) (Client, error) {
	var d document
	if err := json.Unmarshal(text, &d); err != nil {
		return Client{}, ErrDocument
	}
	switch {
	case d.ClientID != id, d.ClientName == "", len(d.RedirectURIs) == 0, d.ClientSecret != nil,
		d.GrantTypes != nil && !slices.Contains(d.GrantTypes, "authorization_code"),
		d.ResponseTypes != nil && !slices.Contains(d.ResponseTypes, "code"):
		return Client{}, ErrDocument
	case d.AuthMethod != "" && d.AuthMethod != "none":
		return Client{}, ErrClientAuth
	}
	return Client{ID: id, Name: d.ClientName, Site: host, Redirects: d.RedirectURIs}, nil
}

func isJSON(contentType string) bool {
	t, _, err := mime.ParseMediaType(contentType)
	return err == nil && (t == "application/json" || (strings.HasPrefix(t, "application/") && strings.HasSuffix(t, "+json")))
}

// publicOnly refuses a connection to anything but the public internet. The
// dialer calls it with the IP address it is about to connect to.
func publicOnly(_, address string, _ syscall.RawConn) error {
	target, err := netip.ParseAddrPort(address)
	if err != nil || !public(target.Addr()) {
		return errNotPublic
	}
	return nil
}

// special are the ranges set aside for a special use (RFC 6890 and the registry
// it made) among the addresses that look like ordinary ones.
var special = []netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"),
	netip.MustParsePrefix("100.64.0.0/10"), // shared by a provider's customers, and by private overlays
	netip.MustParsePrefix("192.0.0.0/24"),
	netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("192.88.99.0/24"),
	netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"),
	netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"),
	netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001:db8::/32"),
	netip.MustParsePrefix("2002::/16"), // holds an IPv4 address of any kind
	netip.MustParsePrefix("3fff::/20"),
}

// global is where every public IPv6 address is.
var global = netip.MustParsePrefix("2000::/3")

func public(ip netip.Addr) bool {
	ip = ip.Unmap()
	if !ip.IsGlobalUnicast() || ip.IsPrivate() || ip.Zone() != "" || (ip.Is6() && !global.Contains(ip)) {
		return false
	}
	return !slices.ContainsFunc(special, func(p netip.Prefix) bool { return p.Contains(ip) })
}
