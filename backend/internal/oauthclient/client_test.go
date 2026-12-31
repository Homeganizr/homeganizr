package oauthclient

import (
	"encoding/base64"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const back = "https://assistant.example/back"

func TestAClientIsReadBackFromItsID(t *testing.T) {
	c, err := Register("Kitchen <b>helper</b>", []string{back, "http://127.0.0.1/callback"})
	require.NoError(t, err)
	read, err := Registered(c.ID)
	require.NoError(t, err)
	assert.Equal(t, c, read)
	assert.Empty(t, read.Site, "nobody vouches for it")
}

func TestARegistrationThatCannotBeUsedIsRefused(t *testing.T) {
	for name, c := range map[string]struct {
		redirects []string
		name      string
		want      error
	}{
		"no address":        {want: ErrNoRedirect},
		"too many":          {redirects: slicesOf(back, maxRedirects+1), want: ErrNoRedirect},
		"one of them wrong": {redirects: []string{back, "javascript:alert(1)"}, want: ErrRedirect},
		"a long name":       {redirects: []string{back}, name: strings.Repeat("x", MaxIDBytes), want: ErrTooLong},
	} {
		_, err := Register(c.name, c.redirects)
		assert.ErrorIs(t, err, c.want, name)
	}
}

func slicesOf(s string, n int) []string {
	out := make([]string, n)
	for i := range out {
		out[i] = s
	}
	return out
}

func TestAnIDThatRegistrationDoesNotMakeIsRefused(t *testing.T) {
	c, err := Register("x", []string{back})
	require.NoError(t, err)
	encoded := func(text string) string { return registeredPrefix + base64.RawURLEncoding.EncodeToString([]byte(text)) }
	for name, id := range map[string]string{
		"empty":               "",
		"only the prefix":     registeredPrefix,
		"without the prefix":  strings.TrimPrefix(c.ID, registeredPrefix),
		"not base64":          registeredPrefix + "%%%",
		"with something more": c.ID + "\n",
		"not JSON":            encoded("hello"),
		"written differently": encoded(`{"r":["` + back + `"],"n":"x"}`),
		"a refused address":   encoded(`{"n":"x","r":["http://192.168.1.10/back"]}`),
		"no address":          encoded(`{"n":"x","r":[]}`),
		"too long":            registeredPrefix + strings.Repeat("A", MaxIDBytes),
	} {
		_, err := Registered(id)
		assert.ErrorIs(t, err, ErrUnknownClient, name)
	}
}

func TestWhichAddressesADescriptionIsReadFrom(t *testing.T) {
	for id, host := range map[string]string{
		"https://assistant.example/client.json":     "assistant.example",
		"https://Assistant.Example:443/client.json": "assistant.example",
		"https://assistant.example/client?v=1":      "assistant.example",
		"https://xn--clude-9lf.example/client.json": "xn--clude-9lf.example",
	} {
		got, ok := Address(id)
		assert.True(t, ok, id)
		assert.Equal(t, host, got, id)
	}
	for _, id := range []string{
		"",
		"http://assistant.example/client.json",
		"HTTPS://assistant.example/client.json",
		"https://assistant.example",
		"https://assistant.example/",
		"https://assistant.example:8443/client.json",
		"https://assistant.example/client.json#x",
		"https://assistant.example/client.json#",
		"https://user@assistant.example/client.json",
		"https://user:pass@assistant.example/client.json",
		"https://assistant.example/a/../client.json",
		"https://assistant.example/a/%2E%2e/client.json",
		"https://assistant.example/./client.json",
		"https://localhost/client.json",
		"https://postgres/client.json",
		"https://postgres./client.json",
		"https://127.0.0.1/client.json",
		"https://192.168.1.10/client.json",
		"https://[::1]/client.json",
		"https://[fd00::1]/client.json",
		"https://assistant.example\\@evil.example/client.json",
		"https://assistant.example/client json",
		"https://cl%D0%B0ude.example/client.json",
		"https://cl%61ude.example/client.json",
		"https://a%E2%80%AEb.example/client.json",
		"https://cl\u0430ude.example/client.json",
		"https://assistant.example/" + strings.Repeat("x", MaxIDBytes),
	} {
		_, ok := Address(id)
		assert.False(t, ok, id)
	}
}

func TestWhichAddressesAClientIsSentBackTo(t *testing.T) {
	for _, address := range []string{
		back, "https://assistant.example/back?x=1", "http://localhost/callback", "http://localhost:49152/callback",
		"http://127.0.0.1:1/", "http://[::1]:8080/callback",
		"https://assistant.example/back%20here", "https://xn--clude-9lf.example/back",
	} {
		assert.True(t, ValidRedirect(address), address)
	}
	for _, address := range []string{
		"", "/back", "//assistant.example/back", "assistant.example/back",
		"http://assistant.example/back", "http://localhost.evil.example/", "http://127.0.0.1.evil.example/", "http://192.168.1.10/",
		"javascript:alert(1)", "data:text/html,x", "cursor://anysphere/callback", "file:///etc/passwd", "https:assistant.example",
		back + "#x", "https://user@assistant.example/back", "http://localhost@evil.example/",
		"https://cl%D0%B0ude.example/back", "https://cl%61ude.example/back", "https://a%E2%80%AEb.example/back", "https://cl%D0%B0ude.example?x=/",
		"http://[::1%25en0]/", "https://a,b.example/", "https://[assistant.example]/",
		"https://assistant.example/a b", "https://assistant.example/\r\nSet-Cookie:x", "https://assistant.example\\@evil.example/",
		"https://assistant.example/\"><script>", "https://" + strings.Repeat("x", MaxRedirectBytes),
	} {
		assert.False(t, ValidRedirect(address), address)
	}
}

func TestAnAddressToGoBackToIsOneTheClientNamed(t *testing.T) {
	c := Client{Redirects: []string{back, "http://localhost/callback", "http://127.0.0.1:3118/callback?x=1", "javascript:alert(1)"}}
	for _, address := range []string{
		back, "http://localhost/callback", "http://localhost:51000/callback", "http://127.0.0.1:9/callback?x=1", "http://127.0.0.1/callback?x=1",
	} {
		assert.True(t, c.Allows(address), address)
	}
	for _, address := range []string{
		"", back + "/", back + "?x=1", "https://assistant.example:8443/back", "https://ASSISTANT.example/back", "https://evil.example/back",
		"http://localhost:51000/other", "http://localhost:51000/callback/", "http://localhost:51000/callback?x=1",
		"http://127.0.0.1:51000/callback", "http://[::1]:51000/callback", "https://localhost/callback",
		"javascript:alert(1)",
	} {
		assert.False(t, c.Allows(address), address)
	}
}
