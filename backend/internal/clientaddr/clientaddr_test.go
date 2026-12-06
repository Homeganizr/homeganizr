package clientaddr

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestParseTrusted(t *testing.T) {
	got, err := ParseTrusted(" 10.0.0.0/8, 192.168.1.10 ,::1,")
	require.NoError(t, err)
	assert.Equal(t, []netip.Prefix{
		netip.MustParsePrefix("10.0.0.0/8"),
		netip.MustParsePrefix("192.168.1.10/32"),
		netip.MustParsePrefix("::1/128"),
	}, got)

	none, err := ParseTrusted("")
	require.NoError(t, err)
	assert.Empty(t, none, "nobody is trusted by default")

	_, err = ParseTrusted("10.0.0.0/8, proxy.internal")
	assert.Error(t, err)
}

func request(remote string, forwarded ...string) *http.Request {
	r := httptest.NewRequestWithContext(context.Background(), http.MethodGet, "/", nil)
	r.RemoteAddr = remote
	for _, f := range forwarded {
		r.Header.Add("X-Forwarded-For", f)
	}
	return r
}

func TestResolve(t *testing.T) {
	trusted, err := ParseTrusted("10.0.0.0/8")
	require.NoError(t, err)
	behindProxy := New(trusted)
	direct := New(nil)

	tests := []struct {
		name string
		r    *Resolver
		req  *http.Request
		want string
	}{
		{"the connection's address", direct, request("203.0.113.7:5000"), "203.0.113.7"},
		{"a client's own header is ignored", direct, request("203.0.113.7:5000", "198.51.100.1"), "203.0.113.7"},
		{"an untrusted connection's header is ignored", behindProxy, request("203.0.113.7:5000", "198.51.100.1"), "203.0.113.7"},
		{"the proxy's header names the client", behindProxy, request("10.0.0.2:5000", "198.51.100.1"), "198.51.100.1"},
		{"read from the right, past trusted proxies", behindProxy, request("10.0.0.2:5000", "1.2.3.4, 198.51.100.1, 10.0.0.3"), "198.51.100.1"},
		{"across several headers", behindProxy, request("10.0.0.2:5000", "1.2.3.4", "198.51.100.1"), "198.51.100.1"},
		{"a client cannot prepend a fake address", behindProxy, request("10.0.0.2:5000", "10.0.0.9, 198.51.100.1"), "198.51.100.1"},
		{"an unreadable hop stops the walk", behindProxy, request("10.0.0.2:5000", "1.2.3.4, garbage"), "10.0.0.2"},
		{"no header from a proxy", behindProxy, request("10.0.0.2:5000"), "10.0.0.2"},
		{"IPv6", direct, request("[2001:db8::1]:5000"), "2001:db8::1"},
		{"IPv4 in IPv6", direct, request("[::ffff:203.0.113.7]:5000"), "203.0.113.7"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, tt.r.Resolve(tt.req).String())
		})
	}
	assert.False(t, direct.Resolve(request("@")).IsValid(), "an unreadable address is unknown")
}

func TestKey(t *testing.T) {
	assert.Equal(t, "203.0.113.7", Key(netip.MustParseAddr("203.0.113.7")))
	assert.Equal(t, "2001:db8:1:2::/64", Key(netip.MustParseAddr("2001:db8:1:2:aaaa::1")))
	assert.Equal(t, Key(netip.MustParseAddr("2001:db8:1:2::1")), Key(netip.MustParseAddr("2001:db8:1:2:ffff::9")), "one /64, one limit")
	assert.Equal(t, "unknown", Key(netip.Addr{}))
}

func TestNetworkKey(t *testing.T) {
	assert.Equal(t, "2001:db8:1::/48", NetworkKey(netip.MustParseAddr("2001:db8:1:2:aaaa::1")))
	assert.Equal(t, NetworkKey(netip.MustParseAddr("2001:db8:1:2::1")), NetworkKey(netip.MustParseAddr("2001:db8:1:ffff::9")), "two /64s of one /48")
	assert.NotEqual(t, NetworkKey(netip.MustParseAddr("2001:db8:1::1")), NetworkKey(netip.MustParseAddr("2001:db8:2::1")))
	assert.Empty(t, NetworkKey(netip.MustParseAddr("203.0.113.7")), "IPv4 has no wider tier")
	assert.Empty(t, NetworkKey(netip.Addr{}))
}

func TestMiddleware(t *testing.T) {
	var got netip.Addr
	h := New(nil).Middleware(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { got = From(r.Context()) }))
	h.ServeHTTP(httptest.NewRecorder(), request("203.0.113.7:1"))
	assert.Equal(t, "203.0.113.7", got.String())
	assert.False(t, From(t.Context()).IsValid())
}
