// Package clientaddr decides which network address a request comes from,
// for the limits kept per address (sign-in tries, setup codes).
//
// It is the connection's address, unless that address is a trusted proxy
// (http.trusted-proxies, none by default): then the X-Forwarded-For header
// is read from the right, skipping trusted proxies, and the first address
// that is not one is the client. A client cannot choose its address by
// sending the header itself, since only a trusted proxy's header is
// believed, and only the part that proxies added.
//
// Addresses are personal data: they are never logged.
package clientaddr

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/netip"
	"strings"
)

// Resolver finds a request's client address.
type Resolver struct {
	trusted []netip.Prefix
}

// ParseTrusted reads a comma-separated list of addresses and CIDR prefixes
// ("10.0.0.0/8, 192.168.1.10"). An empty list trusts nobody.
func ParseTrusted(list string) ([]netip.Prefix, error) {
	var out []netip.Prefix
	for item := range strings.SplitSeq(list, ",") {
		item = strings.TrimSpace(item)
		if item == "" {
			continue
		}
		if p, err := netip.ParsePrefix(item); err == nil {
			out = append(out, p.Masked())
			continue
		}
		a, err := netip.ParseAddr(item)
		if err != nil {
			return nil, errors.New("http.trusted-proxies must list IP addresses or CIDR prefixes, separated by commas")
		}
		a = a.Unmap()
		out = append(out, netip.PrefixFrom(a, a.BitLen()))
	}
	return out, nil
}

// New returns a resolver that believes X-Forwarded-For only from trusted.
func New(trusted []netip.Prefix) *Resolver { return &Resolver{trusted: trusted} }

func (r *Resolver) isTrusted(a netip.Addr) bool {
	for _, p := range r.trusted {
		if p.Contains(a) {
			return true
		}
	}
	return false
}

// Resolve returns the client address of req, or the zero Addr when the
// connection's address cannot be read (a test request, a Unix socket).
func (r *Resolver) Resolve(req *http.Request) netip.Addr {
	remote := parseHostPort(req.RemoteAddr)
	if !remote.IsValid() || !r.isTrusted(remote) {
		return remote
	}
	client := remote
	values := req.Header.Values("X-Forwarded-For")
	for i := len(values) - 1; i >= 0; i-- {
		hops := strings.Split(values[i], ",")
		for j := len(hops) - 1; j >= 0; j-- {
			a, err := netip.ParseAddr(strings.TrimSpace(hops[j]))
			if err != nil {
				// Unreadable: what lies left of it cannot be trusted either.
				return client
			}
			client = a.Unmap()
			if !r.isTrusted(client) {
				return client
			}
		}
	}
	return client
}

func parseHostPort(s string) netip.Addr {
	if ap, err := netip.ParseAddrPort(s); err == nil {
		return ap.Addr().Unmap()
	}
	host, _, err := net.SplitHostPort(s)
	if err != nil {
		host = s
	}
	a, err := netip.ParseAddr(host)
	if err != nil {
		return netip.Addr{}
	}
	return a.Unmap()
}

type addrKey struct{}

// Middleware puts each request's client address in its context.
func (r *Resolver) Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		next.ServeHTTP(w, req.WithContext(context.WithValue(req.Context(), addrKey{}, r.Resolve(req))))
	})
}

// From returns the client address ctx carries (the zero Addr when none).
func From(ctx context.Context) netip.Addr {
	a, _ := ctx.Value(addrKey{}).(netip.Addr)
	return a
}

// Key is the form an address is limited by: an IPv4 address as it is, an
// IPv6 address by its /64 network, since one subscriber usually holds a
// whole /64. An unknown address is "unknown": such requests share one limit.
func Key(a netip.Addr) string {
	switch {
	case !a.IsValid():
		return "unknown"
	case a.Is4():
		return a.String()
	default:
		p, _ := a.Prefix(64) // cannot fail for an IPv6 address
		return p.String()
	}
}

// WidestKey is the one form for a limit kept once per client: its NetworkKey,
// or its Key when it has no wider network.
func WidestKey(a netip.Addr) string {
	if n := NetworkKey(a); n != "" {
		return n
	}
	return Key(a)
}

// NetworkKey is the wider network an address belongs to, for the limit kept
// per network on top of the one per address: an IPv6 address's /48, the
// usual allocation to one site, so that the many /64s one subscriber or one
// attacker can hold count together. An IPv4 address, or an unknown one, has
// no wider network: "".
func NetworkKey(a netip.Addr) string {
	if !a.IsValid() || a.Is4() {
		return ""
	}
	p, _ := a.Prefix(48) // cannot fail for an IPv6 address
	return p.String()
}
