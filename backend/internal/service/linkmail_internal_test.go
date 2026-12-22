package service

import (
	"bufio"
	"io"
	"mime"
	"mime/multipart"
	"net"
	stdmail "net/mail"
	"net/textproto"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

// The three link mails go through the real SMTP sender, which validates and
// renders them, to a relay that keeps what it receives. The plain-text part
// ends with the link line in the member's language.
func TestLinkMailsSurviveRenderingInEachLanguage(t *testing.T) {
	origin := "https://home.example"
	confirmation := &Confirmations{origin: origin}
	invites := &MembershipService{mail: confirmation}
	resets := &PasswordResetService{mail: confirmation, cfg: PasswordResetConfig{Lifetime: time.Hour}}

	for _, c := range []struct {
		language, colon                      string
		confirm, signIn, invite, passwordSet string
	}{
		{"en", ":", "Confirm your email", "Sign in", "Join the household", "Choose a new password"},
		{"fr", "\u00a0:", "Confirme ton adresse e-mail", "Connexion", "Rejoins le foyer", "Choisis un nouveau mot de passe"},
		{"es", ":", "Confirma tu correo", "Iniciar sesión", "Únete al hogar", "Elige una contraseña nueva"},
	} {
		for name, want := range map[string]struct {
			message mail.Message
			line    string
		}{
			"confirmation": {
				confirmation.message(confirmationDelivery{email: "ada@example.com", token: "tok", language: c.language}, false),
				c.confirm + c.colon + " " + origin + "/confirm#token=tok",
			},
			"existing account": {
				confirmation.message(confirmationDelivery{email: "ada@example.com", token: "tok", language: c.language}, true),
				c.signIn + c.colon + " " + origin + "/signin",
			},
			"invite": {
				invites.message(inviteDelivery{email: "kim@example.com", token: "tok", inviter: "ada@example.com", language: c.language, days: 7}, false),
				c.invite + c.colon + " " + origin + "/join#token=tok",
			},
			"password reset": {
				resets.message(passwordResetDelivery{email: "ada@example.com", token: "tok"}, c.language),
				c.passwordSet + c.colon + " " + origin + "/reset-password#token=tok",
			},
		} {
			t.Run(c.language+" "+name, func(t *testing.T) {
				plain, html := sendThroughSMTP(t, want.message)
				assert.True(t, strings.HasSuffix(plain, "\n\n"+want.line), "the plain text ends with the link line: %q", plain)
				assert.Contains(t, html, ">"+want.message.LinkText+"</a>")
			})
		}
	}
}

// sendThroughSMTP sends the message with the real sender to a local relay and
// returns the text and HTML parts it received.
func sendThroughSMTP(t *testing.T, message mail.Message) (plain, html string) {
	t.Helper()
	var listen net.ListenConfig
	listener, err := listen.Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	received := make(chan []byte, 1)
	done := make(chan struct{})
	// Closing the listener ends Accept when the sender never dials, so the
	// goroutine and the port are gone when the test ends.
	t.Cleanup(func() {
		_ = listener.Close()
		<-done
	})
	go func() {
		defer close(done)
		conn, err := listener.Accept()
		if err != nil {
			received <- nil
			return
		}
		defer func() { _ = conn.Close() }()
		_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
		received <- relay(conn)
	}()

	sender, err := mail.NewSMTP(mail.Config{Addr: listener.Addr().String(), Mode: mail.Mailpit, From: "sender@example.test"})
	require.NoError(t, err)
	require.NoError(t, sender.Send(t.Context(), message))

	payload := <-received
	require.NotEmpty(t, payload, "the relay received a message")
	parsed, err := stdmail.ReadMessage(strings.NewReader(string(payload)))
	require.NoError(t, err)
	_, params, err := mime.ParseMediaType(parsed.Header.Get("Content-Type"))
	require.NoError(t, err)
	parts := multipart.NewReader(parsed.Body, params["boundary"])
	for _, into := range []*string{&plain, &html} {
		part, err := parts.NextPart()
		require.NoError(t, err)
		body, err := io.ReadAll(part)
		require.NoError(t, err)
		*into = string(body)
	}
	return plain, html
}

// relay speaks just enough SMTP to accept one message and returns its bytes.
func relay(conn net.Conn) []byte {
	wire := bufio.NewReadWriter(bufio.NewReader(conn), bufio.NewWriter(conn))
	say := func(line string) {
		_, _ = wire.WriteString(line + "\r\n")
		_ = wire.Flush()
	}
	say("220 test relay")
	for {
		line, err := wire.ReadString('\n')
		if err != nil {
			return nil
		}
		switch verb := strings.ToUpper(strings.Fields(line + " ")[0]); verb {
		case "DATA":
			say("354 send message")
			payload, err := textproto.NewReader(wire.Reader).ReadDotBytes()
			if err != nil {
				return nil
			}
			say("250 accepted")
			return payload
		case "QUIT":
			say("221 bye")
			return nil
		default:
			say("250 ok")
		}
	}
}
