package oauthclient

import (
	"io"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const documentID = "https://assistant.example/client.json"

// answer is a web that gives every request the same answer.
type answer func(*http.Request) (*http.Response, error)

func (a answer) RoundTrip(r *http.Request) (*http.Response, error) { return a(r) }

func answers(status int, contentType, body string) answer {
	return func(r *http.Request) (*http.Response, error) {
		return &http.Response{
			StatusCode: status, Request: r, Body: io.NopCloser(strings.NewReader(body)),
			Header: http.Header{"Content-Type": {contentType}, "Location": {"https://elsewhere.example/client.json"}},
		}, nil
	}
}

func TestADescriptionIsRead(t *testing.T) {
	var asked *http.Request
	for _, contentType := range []string{"application/json", "application/json; charset=utf-8", "application/cimd+json"} {
		c, err := newFetcher(answer(func(r *http.Request) (*http.Response, error) {
			asked = r
			return answers(http.StatusOK, contentType, `{"client_id":"`+documentID+`","client_name":"Helper","redirect_uris":["`+back+`"],
				"grant_types":["authorization_code","refresh_token"],"response_types":["code"],"token_endpoint_auth_method":"none","logo_uri":"https://x.example"}`)(r)
		})).Fetch(t.Context(), documentID)
		require.NoError(t, err, contentType)
		assert.Equal(t, Client{ID: documentID, Name: "Helper", Site: "assistant.example", Redirects: []string{back}}, c)
	}
	assert.Equal(t, "Homeganizr", asked.UserAgent())
	assert.Empty(t, asked.Header.Get("Referer"))
}

func TestADescriptionThatCannotBeUsedIsRefused(t *testing.T) {
	document := func(more string) string {
		return `{"client_id":"` + documentID + `","client_name":"Helper","redirect_uris":["` + back + `"]` + more + `}`
	}
	const isJSON = "application/json"
	for name, c := range map[string]struct {
		web  answer
		want error
	}{
		"not found":           {answers(http.StatusNotFound, isJSON, document("")), ErrUnreadable},
		"a redirect":          {answers(http.StatusFound, isJSON, document("")), ErrUnreadable},
		"a web page":          {answers(http.StatusOK, "text/html", document("")), ErrUnreadable},
		"no connection":       {func(*http.Request) (*http.Response, error) { return nil, io.ErrUnexpectedEOF }, ErrUnreadable},
		"too long":            {answers(http.StatusOK, isJSON, document(`,"x":"`+strings.Repeat("x", maxDocumentBytes)+`"`)), ErrDocument},
		"not JSON":            {answers(http.StatusOK, isJSON, "hello"), ErrDocument},
		"another client's":    {answers(http.StatusOK, isJSON, strings.Replace(document(""), "client.json", "other.json", 1)), ErrDocument},
		"no name":             {answers(http.StatusOK, isJSON, strings.Replace(document(""), "Helper", "", 1)), ErrDocument},
		"no address":          {answers(http.StatusOK, isJSON, `{"client_id":"`+documentID+`","client_name":"Helper"}`), ErrDocument},
		"a secret for all":    {answers(http.StatusOK, isJSON, document(`,"client_secret":"x"`)), ErrDocument},
		"another grant":       {answers(http.StatusOK, isJSON, document(`,"grant_types":["client_credentials"]`)), ErrDocument},
		"another response":    {answers(http.StatusOK, isJSON, document(`,"response_types":["token"]`)), ErrDocument},
		"a client with a key": {answers(http.StatusOK, isJSON, document(`,"token_endpoint_auth_method":"private_key_jwt"`)), ErrClientAuth},
	} {
		_, err := newFetcher(c.web).Fetch(t.Context(), documentID)
		assert.ErrorIs(t, err, c.want, name)
	}
}

func TestOnlyTheAddressOfADescriptionIsAsked(t *testing.T) {
	_, err := newFetcher(answer(func(*http.Request) (*http.Response, error) {
		t.Error("a request was made")
		return nil, io.EOF
	})).Fetch(t.Context(), "https://192.168.1.10/client.json")
	require.ErrorIs(t, err, ErrUnknownClient)
}

func TestASlowDescriptionIsGivenUp(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		started := time.Now()
		_, err := newFetcher(answer(func(r *http.Request) (*http.Response, error) {
			<-r.Context().Done()
			return nil, r.Context().Err()
		})).Fetch(t.Context(), documentID)
		require.ErrorIs(t, err, ErrUnreadable)
		assert.Equal(t, fetchTimeout, time.Since(started))
	})
}

// The real transport refuses this computer, although a server answers there.
func TestTheServersOwnNetworkIsNotReached(t *testing.T) {
	reached := false
	server := httptest.NewTLSServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { reached = true }))
	defer server.Close()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, server.URL, nil)
	require.NoError(t, err)
	res, err := NewFetcher().client.Do(req)
	if err == nil {
		_ = res.Body.Close()
	}
	require.ErrorIs(t, err, errNotPublic)
	assert.False(t, reached)
}

func TestWhichIPAddressesArePublic(t *testing.T) {
	for _, ip := range []string{"8.8.8.8", "1.1.1.1", "172.15.0.1", "172.32.0.1", "100.63.0.1", "2606:4700::1111", "::ffff:8.8.8.8"} {
		assert.True(t, public(netip.MustParseAddr(ip)), ip)
	}
	for _, ip := range []string{
		"0.0.0.0", "0.1.2.3", "10.0.0.1", "100.64.0.1", "127.0.0.1", "127.9.9.9", "169.254.169.254", "172.16.0.1", "172.31.255.255",
		"192.0.0.1", "192.0.2.1", "192.88.99.1", "192.168.1.1", "198.18.0.1", "198.51.100.1", "203.0.113.1", "224.0.0.1", "240.0.0.1", "255.255.255.255",
		"::", "::1", "::ffff:127.0.0.1", "::ffff:192.168.1.1", "::ffff:169.254.169.254", "::7f00:1", "64:ff9b::7f00:1", "64:ff9b:1::1", "100::1",
		"fc00::1", "fd12::1", "fe80::1", "fe80::1%en0", "fec0::1", "ff02::1", "2001::1", "2001:db8::1", "2002:7f00:1::", "3fff::1", "5f00::1",
	} {
		assert.False(t, public(netip.MustParseAddr(ip)), ip)
	}
	for _, address := range []string{"127.0.0.1:443", "[::1]:443", "assistant.example:443", ""} {
		assert.ErrorIs(t, publicOnly("tcp", address, nil), errNotPublic, address)
	}
}
