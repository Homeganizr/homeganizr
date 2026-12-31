package service

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/oauthclient"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/toolcatalog"
)

// Connecting an assistant with OAuth (docs/product.md, "Agent access"): the
// member gives it the address of the server, signs in on a page of the server
// (internal/oauthweb) and approves. What it gets works like an access token the
// member made: within the household's limits, until the member ends it.
const (
	// ApprovalLifetime is how long a member who signed in on the page may take
	// to decide.
	ApprovalLifetime = 10 * time.Minute
	// ConnectCodeLifetime is how long the code of an approval works, once.
	ConnectCodeLifetime = time.Minute
	// AccessTokenLifetime is how long an access token works.
	AccessTokenLifetime = time.Hour
	// ConnectionIdleLifetime is how long a connection lasts without being used,
	// and ConnectionLifetime how long at most.
	ConnectionIdleLifetime = 90 * 24 * time.Hour
	ConnectionLifetime     = 365 * 24 * time.Hour
	// refreshAgain is how long the refresh token used last still gets the same
	// pair again: the answer may have been lost on its way. Later, it shows that
	// two parties hold it.
	refreshAgain = time.Minute
	// MaxConnections is the most assistants a member has connected at once. Those
	// connected within AgentTokenCreationWindow are limited like the tokens
	// created (AgentConfig.CreationLimit).
	MaxConnections = 10
	// maxClientNameChars is how much of an assistant's name is kept.
	maxClientNameChars = 60

	// AccessTokenPrefix and RefreshTokenPrefix start the secrets of a
	// connection, so that secret scanners can recognise one.
	AccessTokenPrefix  = "hgo_"
	RefreshTokenPrefix = "hgr_"
	connectSecretBytes = 32
)

// Why a request about a connection is refused.
var (
	// ErrApprovalOver: the page does not wait for the member any more, or not in
	// this browser.
	ErrApprovalOver = errors.New("the approval page does not wait for an answer any more")
	// ErrClientRedirect: the assistant did not name the address it wants the
	// member sent back to.
	ErrClientRedirect = errors.New("the address to send the member back to is not one of the assistant's")
	// ErrClientName: the assistant's name cannot be shown.
	ErrClientName = errors.New("the assistant's name cannot be shown")
	// ErrTooManyConnections and ErrTooManyNewConnections: the member has the most
	// they can, or connected the most they can in 30 days.
	ErrTooManyConnections    = errors.New("the member already has the most connected assistants they can")
	ErrTooManyNewConnections = errors.New("the member connected the most assistants they can in 30 days")
	// ErrInvalidGrant: a code or a refresh token that gets no tokens, whatever
	// the reason.
	ErrInvalidGrant = errors.New("the code or the refresh token does not work")
	// ErrConnectionNotFound: the member has no such connection.
	ErrConnectionNotFound = errors.New("the member has no such connection")

	// errAccessTokenRanOut is an access token past its hour, of a connection
	// that is on. To everyone outside this package it is auth.ErrNotSignedIn.
	errAccessTokenRanOut = fmt.Errorf("%w: the access token ran out", auth.ErrNotSignedIn)
)

// ClientReader reads the description of an assistant whose client_id is the
// address of one (oauthclient.Fetcher).
type ClientReader interface {
	Fetch(ctx context.Context, id string) (oauthclient.Client, error)
}

// ConnectService connects assistants with OAuth.
type ConnectService struct {
	agents  *AgentService
	clients ClientReader
}

// NewConnectService returns the service.
func NewConnectService(agents *AgentService, clients ClientReader) *ConnectService {
	return &ConnectService{agents: agents, clients: clients}
}

// ConnectRequest is what an assistant asks for, as the caller checked it.
type ConnectRequest struct {
	ClientID      string
	ReturnTo      string
	State         string
	CodeChallenge string // S256
	// Access is store.AgentAccessRead or store.AgentAccessReadWrite.
	Access string
}

// check refuses a request whose assistant is known without asking anybody and
// does not fit it. For one that has to be read from the web first, Pending
// checks again.
func (r ConnectRequest) check() error {
	if _, ok := oauthclient.Address(r.ClientID); ok {
		if !oauthclient.ValidRedirect(r.ReturnTo) {
			return ErrClientRedirect
		}
		return nil
	}
	_, err := registeredClient(r)
	return err
}

func registeredClient(r ConnectRequest) (oauthclient.Client, error) {
	c, err := oauthclient.Registered(r.ClientID)
	if err != nil {
		return oauthclient.Client{}, err
	}
	return checkedClient(c, r.ReturnTo)
}

// checkedClient returns the client with its name as it is shown and stored, once it may
// be sent back to returnTo.
func checkedClient(c oauthclient.Client, returnTo string) (oauthclient.Client, error) {
	if !c.Allows(returnTo) {
		return oauthclient.Client{}, ErrClientRedirect
	}
	name, ok := ClientName(c.Name)
	if !ok {
		return oauthclient.Client{}, ErrClientName
	}
	if name == "" {
		u, err := url.Parse(returnTo)
		if err != nil {
			return oauthclient.Client{}, ErrClientRedirect
		}
		name, _ = ClientName(u.Hostname())
	}
	c.Name = name
	return c, nil
}

// ClientName is an assistant's name as it is shown and stored: cleaned like the
// name of a token, and cut where it is too long. "" for none; false for one that
// holds control or invisible characters, which could make it look like another.
func ClientName(name string) (string, bool) {
	if chars := []rune(name); len(chars) > maxClientNameChars {
		name = string(chars[:maxClientNameChars])
	}
	clean, problem := cleanLine(name, maxClientNameChars)
	return clean, problem == lineOK || (problem == lineBlank && strings.TrimSpace(name) == "")
}

// PendingApproval is a member who signed in on the page. The page holds Proof and
// the browser's cookie Cookie; neither is worth anything without the other.
type PendingApproval struct {
	Proof, Cookie string
	ExpiresAt     time.Time
	// SecondStep is set, and the rest empty, when the member has to give a code
	// first.
	SecondStep *SecondStep
}

// Check refuses a request whose assistant is known without asking anybody, and
// does not fit it: ErrClientRedirect, ErrClientName or oauthclient's errors.
func (s *ConnectService) Check(r ConnectRequest) error { return r.check() }

// SignIn takes the member's email and password for the request. They count as at
// any sign-in (AccountService.SignIn, whose refusals it returns), but no session
// starts and the browser is not remembered.
func (s *ConnectService) SignIn(ctx context.Context, r ConnectRequest, email, password string, client Client) (PendingApproval, error) {
	if err := r.check(); err != nil {
		return PendingApproval{}, err
	}
	p, open, err := s.pending(r)
	if err != nil {
		return PendingApproval{}, err
	}
	out, err := s.agents.accounts.signIn(ctx, email, password, client, open)
	if err != nil {
		return PendingApproval{}, err
	}
	if out.SecondStep != nil {
		return PendingApproval{SecondStep: out.SecondStep}, nil
	}
	return *p, nil
}

// CompleteSignIn takes the member's code after SignIn asked for one. Its
// refusals are those of AccountService.CompleteSignIn.
func (s *ConnectService) CompleteSignIn(ctx context.Context, r ConnectRequest, proof, code string, client Client) (PendingApproval, error) {
	if err := r.check(); err != nil {
		return PendingApproval{}, err
	}
	p, open, err := s.pending(r)
	if err != nil {
		return PendingApproval{}, err
	}
	if _, err := s.agents.accounts.completeSignIn(ctx, proof, code, client, open); err != nil {
		return PendingApproval{}, err
	}
	return *p, nil
}

// pending makes the two values of an approval, and the opener that stores it.
func (s *ConnectService) pending(r ConnectRequest) (*PendingApproval, opener, error) {
	proof, proofHash, err := newSessionToken()
	if err != nil {
		return nil, nil, err
	}
	cookie, cookieHash, err := newSessionToken()
	if err != nil {
		return nil, nil, err
	}
	p := &PendingApproval{Proof: proof, Cookie: cookie}
	return p, func(ctx context.Context, memberID uuid.UUID) error {
		now := s.agents.accounts.now()
		p.ExpiresAt = now.Add(ApprovalLifetime)
		return s.agents.accounts.Connections.CreateApproval(ctx, store.NewOAuthApproval{
			ProofHash: proofHash, CookieHash: cookieHash, MemberID: memberID,
			ClientID: r.ClientID, ReturnTo: r.ReturnTo, State: r.State, CodeChallenge: r.CodeChallenge, Asked: r.Access,
			CreatedAt: now, ExpiresAt: p.ExpiresAt,
		})
	}, nil
}

// ApprovalPage is what the member is asked.
type ApprovalPage struct {
	MemberName, Email, Language string
	ClientName                  string
	// ClientSite is the host the assistant's description was read from, or "":
	// nobody can say then who it really is.
	ClientSite string
	ReturnTo   string
	// Asked is the most access the member can give.
	Asked string
	// AccessOff: the household has agent access off, so the assistant can do
	// nothing for now.
	AccessOff bool
}

// Approval returns what the member is asked. It finds out who the assistant says
// it is, for one whose client_id is the address of its description: only now,
// so that nobody but a member can make this server send a request. An assistant
// that cannot be connected ends the approval: oauthclient's errors,
// ErrClientRedirect or ErrClientName.
func (s *ConnectService) Approval(ctx context.Context, proof, cookie string) (ApprovalPage, error) {
	a := s.agents.accounts
	ctx = auth.Without(ctx)
	var (
		found  store.OAuthApproval
		member store.Member
		cred   store.Credential
		st     store.AgentSettings
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if found, err = s.waiting(ctx, proof, cookie); err != nil {
			return err
		}
		if member, err = a.Members.Get(ctx, found.MemberID); err != nil {
			return err
		}
		if cred, err = a.Credentials.GetByMember(ctx, found.MemberID); err != nil {
			return err
		}
		st, err = a.Households.GetAgentSettings(ctx)
		return err
	})
	if err != nil {
		return ApprovalPage{}, approvalError(err)
	}
	page := ApprovalPage{
		MemberName: member.Name, Email: cred.Email, Language: member.Language,
		ReturnTo: found.ReturnTo, Asked: found.Asked, AccessOff: !st.Enabled,
	}
	if found.ClientName != nil {
		page.ClientName = *found.ClientName
		if found.ClientSite != nil {
			page.ClientSite = *found.ClientSite
		}
		return page, nil
	}
	client, err := s.readClient(ctx, found)
	if err != nil {
		if dropErr := s.drop(ctx, found); dropErr != nil {
			return page, errors.Join(err, dropErr)
		}
		return page, err
	}
	page.ClientName, page.ClientSite = client.Name, client.Site
	return page, approvalError(a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.Hold(ctx, found.MemberID); err != nil {
			return err
		}
		var site *string
		if client.Site != "" {
			site = &client.Site
		}
		return a.Connections.NameClient(ctx, found.ProofHash, client.Name, site)
	}))
}

// readClient finds out who the assistant of an approval says it is.
func (s *ConnectService) readClient(ctx context.Context, a store.OAuthApproval) (oauthclient.Client, error) {
	if _, ok := oauthclient.Address(a.ClientID); !ok {
		return registeredClient(ConnectRequest{ClientID: a.ClientID, ReturnTo: a.ReturnTo})
	}
	c, err := s.clients.Fetch(ctx, a.ClientID)
	if err != nil {
		if errors.Is(err, oauthclient.ErrUnreadable) {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "the description of an assistant could not be read",
				memberAttr(a.MemberID), observability.Err(err))
		}
		return oauthclient.Client{}, err
	}
	if c.Name == "" {
		return oauthclient.Client{}, ErrClientName
	}
	return checkedClient(c, a.ReturnTo)
}

// drop deletes an approval that leads nowhere.
func (s *ConnectService) drop(ctx context.Context, found store.OAuthApproval) error {
	a := s.agents.accounts
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.Hold(ctx, found.MemberID); err != nil {
			return err
		}
		return a.Connections.Refuse(ctx, found.ProofHash)
	})
	if errors.Is(err, store.ErrNotFound) {
		return nil
	}
	return err
}

// waiting finds, inside a transaction, the approval that the page's proof and
// the browser's cookie belong to; store.ErrNotFound when it does not wait any
// more.
func (s *ConnectService) waiting(ctx context.Context, proof, cookie string) (store.OAuthApproval, error) {
	proofHash, ok := sessionTokenHash(proof)
	cookieHash, both := sessionTokenHash(cookie)
	if !ok || !both {
		return store.OAuthApproval{}, store.ErrNotFound
	}
	found, err := s.agents.accounts.Connections.GetApproval(ctx, proofHash, cookieHash)
	if err != nil {
		return store.OAuthApproval{}, err
	}
	if found.ConnectionID != nil || !s.agents.accounts.now().Before(found.ExpiresAt) {
		return store.OAuthApproval{}, store.ErrNotFound
	}
	return found, nil
}

func approvalError(err error) error {
	if errors.Is(err, store.ErrNotFound) {
		return ErrApprovalOver
	}
	return err
}

// Answered is where the member's browser goes with their answer.
type Answered struct {
	ReturnTo, State string
	// Code is "" when the member refused.
	Code string
	// Language is the member's. It is there with an error too, once the member is
	// known.
	Language string
}

// Approve gives the assistant access, at most what it asked for, and returns the
// code it exchanges for its tokens. ErrApprovalOver, ErrTooManyConnections or
// ErrTooManyNewConnections.
func (s *ConnectService) Approve(ctx context.Context, proof, cookie, access string) (Answered, error) {
	if access != store.AgentAccessRead && access != store.AgentAccessReadWrite {
		return Answered{}, ErrInvalidAccess
	}
	raw, codeHash, err := newSessionToken()
	if err != nil {
		return Answered{}, err
	}
	found, language, err := s.answer(ctx, proof, cookie, func(ctx context.Context, found store.OAuthApproval) error {
		if found.Asked != store.AgentAccessReadWrite && access == store.AgentAccessReadWrite {
			return ErrInvalidAccess
		}
		now := s.agents.accounts.now()
		if err := s.room(ctx, found.MemberID, now); err != nil {
			return err
		}
		return s.agents.accounts.Connections.Approve(ctx, found.ProofHash, access, codeHash, now.Add(ConnectCodeLifetime))
	})
	if err != nil {
		return Answered{Language: language}, err
	}
	return Answered{ReturnTo: found.ReturnTo, State: found.State, Code: raw, Language: language}, nil
}

// Refuse ends the approval: the assistant is told that the member said no.
func (s *ConnectService) Refuse(ctx context.Context, proof, cookie string) (Answered, error) {
	found, language, err := s.answer(ctx, proof, cookie, func(ctx context.Context, found store.OAuthApproval) error {
		return s.agents.accounts.Connections.Refuse(ctx, found.ProofHash)
	})
	if err != nil {
		return Answered{Language: language}, err
	}
	return Answered{ReturnTo: found.ReturnTo, State: found.State, Language: language}, nil
}

// answer runs write on the approval that waits, with its member's row held. It
// also returns the member's language, "" as long as nobody is known.
func (s *ConnectService) answer(ctx context.Context, proof, cookie string, write func(context.Context, store.OAuthApproval) error) (store.OAuthApproval, string, error) {
	a := s.agents.accounts
	var (
		found    store.OAuthApproval
		language string
	)
	err := a.Tx.Do(auth.Without(ctx), func(ctx context.Context) error {
		before, err := s.waiting(ctx, proof, cookie)
		if err != nil {
			return err
		}
		if err := a.Members.HoldExclusive(ctx, before.MemberID); err != nil {
			return err
		}
		// Read again now that nobody else can answer it.
		if found, err = s.waiting(ctx, proof, cookie); err != nil {
			return err
		}
		if found.ClientName == nil {
			return store.ErrNotFound
		}
		member, err := a.Members.Get(ctx, found.MemberID)
		if err != nil {
			return err
		}
		language = member.Language
		return write(ctx, found)
	})
	return found, language, approvalError(err)
}

// room refuses one more connection to a member who has the most they can. The
// caller holds the member's row.
func (s *ConnectService) room(ctx context.Context, memberID uuid.UUID, now time.Time) error {
	repo := s.agents.accounts.Connections
	n, err := repo.CountActive(ctx, memberID, now)
	if err != nil {
		return err
	}
	if n >= MaxConnections {
		return ErrTooManyConnections
	}
	if n, err = repo.CountCreatedSince(ctx, memberID, now.Add(-AgentTokenCreationWindow)); err != nil {
		return err
	}
	if n >= s.agents.cfg.CreationLimit {
		return ErrTooManyNewConnections
	}
	return nil
}

// ConnectionTokens are what an assistant gets for a code or a refresh token.
type ConnectionTokens struct {
	Access, Refresh string
	ExpiresIn       time.Duration
	// Granted is store.AgentAccessRead or store.AgentAccessReadWrite.
	Granted string
}

// CodeExchange is an assistant's request for its first tokens.
type CodeExchange struct {
	ClientID, Code, Verifier string
	// ReturnTo is "" when the assistant left it out.
	ReturnTo string
}

// Exchange connects the assistant: it gives the tokens for a code, once. Every
// refusal is ErrInvalidGrant, or a *TooManyError after too many. A code that was
// exchanged before, shown with the right verifier, ends the connection it made:
// somebody else has a copy.
func (s *ConnectService) Exchange(ctx context.Context, in CodeExchange, client Client) (ConnectionTokens, error) {
	ctx = auth.Without(ctx)
	codeHash, ok := sessionTokenHash(in.Code)
	if !ok {
		return ConnectionTokens{}, s.refused(ctx, client)
	}
	pair, err := newConnectionSecrets()
	if err != nil {
		return ConnectionTokens{}, err
	}
	id, err := uuid.NewV7()
	if err != nil {
		return ConnectionTokens{}, fmt.Errorf("connection id: %w", err)
	}
	a := s.agents.accounts
	var (
		found store.OAuthApproval
		ended uuid.UUID
		out   ConnectionTokens
	)
	err = a.Tx.Do(ctx, func(ctx context.Context) error {
		before, err := a.Connections.GetByCode(ctx, codeHash)
		if err != nil {
			return err
		}
		if err := a.Members.HoldExclusive(ctx, before.MemberID); err != nil {
			return err
		}
		if found, err = a.Connections.GetByCode(ctx, codeHash); err != nil {
			return err
		}
		if found.ClientID != in.ClientID || (in.ReturnTo != "" && in.ReturnTo != found.ReturnTo) || !verifies(in.Verifier, found.CodeChallenge) {
			return ErrInvalidGrant
		}
		now := a.now()
		if found.ConnectionID != nil {
			if on, err := a.Connections.End(ctx, found.MemberID, *found.ConnectionID, now); err != nil {
				return err
			} else if on {
				ended = *found.ConnectionID
			}
			return nil
		}
		if found.Access == nil || found.ClientName == nil || found.CodeExpiresAt == nil || !now.Before(*found.CodeExpiresAt) {
			return ErrInvalidGrant
		}
		if err := s.room(ctx, found.MemberID, now); errors.Is(err, ErrTooManyConnections) || errors.Is(err, ErrTooManyNewConnections) {
			return ErrInvalidGrant
		} else if err != nil {
			return err
		}
		end := now.Add(ConnectionLifetime)
		c := store.NewOAuthConnection{
			ID: id, MemberID: found.MemberID, ClientID: found.ClientID, ClientName: *found.ClientName, ClientSite: found.ClientSite,
			Access: *found.Access, Tools: connectionTools(*found.Access),
			FamilyHash: pair.familyHash(), RefreshHash: pair.refreshHash(), RefreshExpiresAt: now.Add(ConnectionIdleLifetime),
			AccessHash: pair.accessHash(), AccessExpiresAt: now.Add(AccessTokenLifetime), CreatedAt: now, ExpiresAt: end,
		}
		if err := a.Connections.CreateConnection(ctx, c); err != nil {
			return err
		}
		out = pair.tokens(AccessTokenLifetime, c.Access)
		return a.Connections.UseCode(ctx, codeHash, id)
	})
	switch {
	case errors.Is(err, store.ErrNotFound), errors.Is(err, ErrInvalidGrant):
		return ConnectionTokens{}, s.refused(ctx, client)
	case err != nil:
		return ConnectionTokens{}, err
	case out.Access == "":
		if ended != uuid.Nil {
			s.endedForCopy(ctx, found.MemberID, ended, "code")
		}
		return ConnectionTokens{}, s.refused(ctx, client)
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "assistant connected",
		memberAttr(found.MemberID), slog.String(observability.KeyConnectionID, id.String()), slog.String(keyAccess, *found.Access))
	a.publish(ctx, events.ToMember(found.MemberID), events.Message{Type: events.TypeAgentTokensChanged})
	return out, nil
}

// connectionTools are the tools an assistant is given: every one the access
// permits, also those the household has switched off now, which AgentPolicy keeps
// from it as long as they are. One that a later version adds is not given.
func connectionTools(access string) []string {
	var tools []string
	for _, t := range toolcatalog.All() {
		if t.ReadOnly || access == store.AgentAccessReadWrite {
			tools = append(tools, t.Name)
		}
	}
	return tools
}

// Refresh gives the next pair of tokens for a refresh token, which works once.
// The one used last gets the same pair again for refreshAgain; any older one
// ends the connection: two parties hold it. Refusals are those of Exchange.
func (s *ConnectService) Refresh(ctx context.Context, clientID, refresh string, client Client) (ConnectionTokens, error) {
	ctx = auth.Without(ctx)
	raw, ok := connectSecret(refresh, RefreshTokenPrefix, 2*connectSecretBytes)
	if !ok {
		return ConnectionTokens{}, s.refused(ctx, client)
	}
	salt := make([]byte, connectSecretBytes)
	if _, err := rand.Read(salt); err != nil {
		return ConnectionTokens{}, fmt.Errorf("refresh: %w", err)
	}
	used := connectionSecrets{refresh: raw}
	a := s.agents.accounts
	var (
		found store.OAuthRefresh
		ended bool
		out   ConnectionTokens
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		before, err := a.Connections.GetByFamily(ctx, used.familyHash())
		if err != nil {
			return err
		}
		if err := a.Members.HoldExclusive(ctx, before.MemberID); err != nil {
			return err
		}
		if found, err = a.Connections.GetByFamily(ctx, used.familyHash()); err != nil {
			return err
		}
		now := a.now()
		if found.RevokedAt != nil || found.ClientID != clientID || !now.Before(found.RefreshExpiresAt) {
			return ErrInvalidGrant
		}
		switch hash := used.refreshHash(); {
		case subtle.ConstantTimeCompare(hash, found.RefreshHash) == 1:
			next := used.next(salt)
			accessEnd := earliest(now.Add(AccessTokenLifetime), found.ExpiresAt)
			out = next.tokens(accessEnd.Sub(now), found.Access)
			return a.Connections.Rotate(ctx, store.OAuthRotation{
				ID: found.ID, UsedRefreshHash: hash, RotationSalt: salt, RotatedAt: now,
				RefreshHash: next.refreshHash(), RefreshExpiresAt: earliest(now.Add(ConnectionIdleLifetime), found.ExpiresAt),
				AccessHash: next.accessHash(), AccessExpiresAt: accessEnd,
			})
		case found.RotatedAt != nil && now.Sub(*found.RotatedAt) < refreshAgain && subtle.ConstantTimeCompare(hash, found.UsedRefreshHash) == 1:
			out = used.next(found.RotationSalt).tokens(found.AccessExpiresAt.Sub(now), found.Access)
			return nil
		}
		ended, err = a.Connections.End(ctx, found.MemberID, found.ID, now)
		return err
	})
	switch {
	case errors.Is(err, store.ErrNotFound), errors.Is(err, ErrInvalidGrant):
		return ConnectionTokens{}, s.refused(ctx, client)
	case err != nil:
		return ConnectionTokens{}, err
	case ended:
		s.endedForCopy(ctx, found.MemberID, found.ID, "refresh_token")
	}
	if out.Access == "" {
		return ConnectionTokens{}, s.refused(ctx, client)
	}
	return out, nil
}

// refused counts a code or a token that did not work, with the failed uses of
// access tokens.
func (s *ConnectService) refused(ctx context.Context, client Client) error {
	if err := s.agents.failedUse(ctx, client); !errors.Is(err, auth.ErrNotSignedIn) {
		return err
	}
	return ErrInvalidGrant
}

// endedForCopy tells that a connection was ended because a secret of it that
// works once came back.
func (s *ConnectService) endedForCopy(ctx context.Context, memberID, id uuid.UUID, secret string) {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "connection of an assistant ended: a secret that works once was used again",
		memberAttr(memberID), slog.String(observability.KeyConnectionID, id.String()), slog.String(keySecretKind, secret))
	s.agents.accounts.publish(ctx, events.ToMember(memberID), events.Message{Type: events.TypeAgentTokensChanged})
}

// keySecretKind is the log key of which kind of secret came back.
const keySecretKind = "secret_kind"

// Revoke ends the connection that an access token or a refresh token belongs to,
// at the assistant's own wish. A token that belongs to none, or to another
// assistant than clientID, is no error, but counts as a failed use:
// *TooManyError after too many. clientID may be "": who holds the token can end
// it.
func (s *ConnectService) Revoke(ctx context.Context, clientID, token string, client Client) error {
	ctx = auth.Without(ctx)
	a := s.agents.accounts
	var (
		memberID, id uuid.UUID
		owner        string
		ended        bool
	)
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if hash, ok := accessTokenHash(token); ok {
			g, err := a.Connections.GetByAccess(ctx, hash)
			if err != nil {
				return err
			}
			memberID, id, owner = g.MemberID, g.ID, g.ClientID
		} else if raw, ok := connectSecret(token, RefreshTokenPrefix, 2*connectSecretBytes); ok {
			g, err := a.Connections.GetByFamily(ctx, connectionSecrets{refresh: raw}.familyHash())
			if err != nil {
				return err
			}
			memberID, id, owner = g.MemberID, g.ID, g.ClientID
		} else {
			return store.ErrNotFound
		}
		if clientID != "" && clientID != owner {
			return store.ErrNotFound
		}
		if err := a.Members.Hold(ctx, memberID); err != nil {
			return err
		}
		var err error
		ended, err = a.Connections.End(ctx, memberID, id, a.now())
		return err
	})
	if errors.Is(err, store.ErrNotFound) {
		if err := s.agents.failedUse(ctx, client); !errors.Is(err, auth.ErrNotSignedIn) {
			return err
		}
		return nil
	}
	if err != nil || !ended {
		return err
	}
	s.connectionEnded(ctx, memberID, id)
	return nil
}

func (s *ConnectService) connectionEnded(ctx context.Context, memberID, id uuid.UUID) {
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "connection of an assistant ended",
		memberAttr(memberID), slog.String(observability.KeyConnectionID, id.String()))
	s.agents.accounts.publish(ctx, events.ToMember(memberID), events.Message{Type: events.TypeAgentTokensChanged})
}

// List returns the signed-in member's own connections that are on, the newest
// first.
func (s *ConnectService) List(ctx context.Context) ([]store.OAuthConnection, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return nil, errNotSignedIn
	}
	a := s.agents.accounts
	var out []store.OAuthConnection
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		out, err = a.Connections.ListConnections(ctx, id.MemberID, a.now(), MaxConnections)
		return err
	})
	return out, err
}

// End ends one of the signed-in member's connections: the assistant's next call
// is refused. Another member's, or none, is ErrConnectionNotFound; one that has
// ended already is left as it is.
func (s *ConnectService) End(ctx context.Context, connectionID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := s.agents.allow(ctx, id.MemberID); err != nil {
		return err
	}
	a := s.agents.accounts
	ended := false
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		if err := a.Members.Hold(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		owns, err := a.Connections.Owns(ctx, id.MemberID, connectionID)
		if err != nil {
			return err
		}
		if !owns {
			return ErrConnectionNotFound
		}
		ended, err = a.Connections.End(ctx, id.MemberID, connectionID, a.now())
		return err
	})
	if err != nil || !ended {
		return err
	}
	s.connectionEnded(ctx, id.MemberID, connectionID)
	return nil
}

// identifyConnection is identify for the access token of a connected assistant.
func (s *AgentService) identifyConnection(ctx context.Context, accessHash []byte, renew bool) (auth.Identity, error) {
	a := s.accounts
	now := a.now()
	var id auth.Identity
	err := a.Tx.Do(ctx, func(ctx context.Context) error {
		g, err := a.Connections.GetByAccess(ctx, accessHash)
		if err != nil {
			return err
		}
		if g.RevokedAt != nil {
			return auth.ErrNotSignedIn
		}
		if !now.Before(g.AccessExpiresAt) {
			return errAccessTokenRanOut
		}
		touch := renew && (g.LastUsedAt == nil || now.Sub(*g.LastUsedAt) >= AgentTokenUseEvery)
		if touch {
			if err := a.Members.Hold(ctx, g.MemberID); err != nil {
				return err
			}
		}
		m, err := a.Members.Get(ctx, g.MemberID)
		if err != nil {
			return err
		}
		id = auth.Identity{
			MemberID: g.MemberID, Language: m.Language, TimeFormat: m.TimeFormat,
			Agent: &auth.AgentGrant{TokenID: g.ID, ReadOnly: g.Access != store.AgentAccessReadWrite, Tools: slices.Clone(g.Tools)},
		}
		if touch {
			return a.Connections.Touch(ctx, g.ID, now, now.Add(-AgentTokenUseEvery))
		}
		return nil
	})
	if errors.Is(err, store.ErrNotFound) {
		return auth.Identity{}, auth.ErrNotSignedIn
	}
	if err != nil {
		return auth.Identity{}, err
	}
	return id, nil
}

// verifies tells whether the verifier is the one the challenge was made from
// (RFC 7636, S256).
func verifies(verifier, challenge string) bool {
	if len(verifier) < 43 || len(verifier) > 128 {
		return false
	}
	sum := sha256.Sum256([]byte(verifier))
	return subtle.ConstantTimeCompare([]byte(base64.RawURLEncoding.EncodeToString(sum[:])), []byte(challenge)) == 1
}

func earliest(a, b time.Time) time.Time {
	if b.Before(a) {
		return b
	}
	return a
}

// connectionSecrets are the raw secrets of a connection. The first half of the
// refresh token stays the same as long as the connection lasts, so that one used
// before is recognised; the second half is new each time.
type connectionSecrets struct {
	access, refresh []byte
}

func newConnectionSecrets() (connectionSecrets, error) {
	raw := make([]byte, 3*connectSecretBytes)
	if _, err := rand.Read(raw); err != nil {
		return connectionSecrets{}, fmt.Errorf("connection secrets: %w", err)
	}
	return connectionSecrets{access: raw[:connectSecretBytes], refresh: raw[connectSecretBytes:]}, nil
}

// next is the pair that a refresh token gets, made from it and a random salt:
// the same token gets the same pair again without a secret being stored, and
// neither the token nor the salt gives the pair alone.
func (c connectionSecrets) next(salt []byte) connectionSecrets {
	part := func(label string) []byte {
		mac := hmac.New(sha256.New, c.refresh)
		mac.Write([]byte(label))
		mac.Write(salt)
		return mac.Sum(nil)
	}
	return connectionSecrets{
		access:  part("access"),
		refresh: append(slices.Clone(c.refresh[:connectSecretBytes]), part("refresh")...),
	}
}

func (c connectionSecrets) familyHash() []byte  { return hashOf(c.refresh[:connectSecretBytes]) }
func (c connectionSecrets) refreshHash() []byte { return hashOf(c.refresh) }
func (c connectionSecrets) accessHash() []byte  { return hashOf(c.access) }

func hashOf(raw []byte) []byte {
	sum := sha256.Sum256(raw)
	return sum[:]
}

func (c connectionSecrets) tokens(expiresIn time.Duration, granted string) ConnectionTokens {
	return ConnectionTokens{
		Access:    AccessTokenPrefix + base64.RawURLEncoding.EncodeToString(c.access),
		Refresh:   RefreshTokenPrefix + base64.RawURLEncoding.EncodeToString(c.refresh),
		ExpiresIn: expiresIn, Granted: granted,
	}
}

// connectSecret reads a secret of a connection: its prefix, then size bytes in
// canonical unpadded base64url.
func connectSecret(text, prefix string, size int) ([]byte, bool) {
	encoded, ok := strings.CutPrefix(text, prefix)
	if !ok || len(encoded) != base64.RawURLEncoding.EncodedLen(size) {
		return nil, false
	}
	raw, err := base64.RawURLEncoding.Strict().DecodeString(encoded)
	return raw, err == nil && len(raw) == size
}

func accessTokenHash(token string) ([]byte, bool) {
	raw, ok := connectSecret(token, AccessTokenPrefix, connectSecretBytes)
	if !ok {
		return nil, false
	}
	return hashOf(raw), true
}
