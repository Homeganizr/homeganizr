---
title: Model Context Protocol
tags:
  - architecture
---

# Model Context Protocol

Status: The tool catalogue is served and a member's agent calls it with a connection approved on the server's own page (OAuth) or with a personal access token, within the household's limits and its own.

Part of [[architecture]]. See [[product#Agent access]] for the member-facing specification.

## Agent access (MCP)

The backend serves MCP over streamable HTTP at `/mcp` using the official Go SDK. The tool catalogue comes from the OpenAPI contract.

- **Generated from the contract.** A generator (`backend/tools/mcpgen`, run by `mise run generate`) reads `api/openapi.yaml` and produces one MCP tool per operation: its name from the `operationId` converted to snake_case, its description from the summary and description, its input schema from the parameters and request body, without read-only properties. A generated tool is data, not logic: at run time each call is turned into the operation's HTTP request and sent through the request pipeline, which is the only way the MCP code can reach an operation.
- The generator skips operations marked `x-mcp: false`, including sign-in, the first-run setup, the live upgrade, invite and member administration, and the token and household-limit operations of [[#Member access]]. Deleting a task has its tool, `delete_task` (owner's decision, 2026-12-08: the delete keeps the row, see [[product#Deleting]]). `mise run check-generated` catches output out of step with the contract.
- Tool calls use the [[architecture#Layers|shared request pipeline]] for operation checks, validation, binding and handler dispatch. The service still enforces domain rules.
- Each tool call gets its own request id; the id of the HTTP request that carried it is logged beside it as `parent_request_id`. A call logs one Info line when it completes, with the tool, the outcome and the duration, and never its arguments or its result. The server is stateless, so a session's opening (`initialize` or `server/discover`) is logged as `mcp session opened` and there is no closing to log. An MCP method that fails inside the server logs an Error, `mcp method failed`. A transport failure is logged at Error once, by the SDK through our logger; our own line for it is at Debug.
- A panic in an MCP method is recovered, logged (its Go type and the stack, never its value) and counted through the shared recovery code. A dispatched tool reports failures in its tool result. Pipeline responses with status 400 or 413 become `invalid_arguments`. A 422 keeps the API error code. JSON-RPC method and protocol errors use the protocol error response.
- A tool result that is a JSON object is returned as structured content; a list is returned as text only.
- One deliberate difference: an unknown argument name is refused over MCP, so the published input schema stays truthful, while HTTP ignores an unknown query parameter.
- Each tool is bound to its operation: a call whose path arguments would route to a different operation is refused, path values are escaped so they stay one segment, and `mcpgen` fails when a templated path could be shadowed by a sibling route.
- `/mcp` accepts one message per request. Batches receive the dedicated HTTP 400 refusal before SDK negotiation. Empty bodies, body limits, and HTTP or MCP negotiation failures use the applicable transport response.
- For a single message that reaches JSON-RPC validation, invalid JSON or UTF-8 returns HTTP 400 with code `-32700` and a null id. An invalid JSON-RPC envelope returns HTTP 400 with code `-32600` and the request id when it can be read, or a null id otherwise. An unknown method call returns code `-32601` with the request id, using HTTP 400 for legacy MCP versions and HTTP 404 from `2026-07-28`. The protocol errors use fixed English text.
- **Places of a task.** `create_task` and `update_task` take `place_ids` (up to 10, never Home); every task answer returns `places`. In `update_task`, leaving `place_ids` out keeps the places, an empty list clears them, and `null` is refused.
- **The member's own profile.** `get_me` reads the member's name and colour; `update_my_profile` changes them and needs write access. No tool changes a password or an email: both need the password typed by the person ([[product#Me]]).
- **Steps of a task.** `create_task` and `update_task` take `steps`, a list of `{id?, text}` (up to 20) with the same rule for a missing value; every task answer returns `steps` with `ticked` and, when the task has an open occurrence, `open_occurrence_id`. `set_step_ticked` ticks or unticks one step of the open occurrence ([[scheduling#The steps of a task]]).
- **Items of a task.** `create_task` and `update_task` take `item_ids`; every task answer returns `items`. The identifiers come from `search_things` or `list_items`. In `update_task`, leaving `item_ids` out keeps the items, an empty list clears them, and `null` is refused. `get_item` returns `tasks` and `more_tasks`. A switch of the household or of a token removes a tool, not a kind of information: `get_task` shows the details of items when the Things tools are off, and `get_item` shows task titles when the task tools are off ([[scheduling#The items of a task]]).
- **Agents are not checked for a version.** The refusal of an app that is too old ([[architecture#HTTP server rules]]) never applies to `/mcp`. The health tool returns `minimum_app_version` and `recommended_app_version` with the rest of the health answer. It also says whether the server is a demo, and so does `/mcp-setup.md`. On a `public` demo the tool of a refused operation answers `not_in_public_demo` ([[product#Demo servers]]).
- `mise run generate` generates the test fixture from `backend/tools/mcpgen/testdata/spec.yaml`. The MCP tests compare selected HTTP and MCP operation refusals. Transport tests cover MCP-specific behaviour.

## Member access

See [[product#Agent access]] for what a member and the owner see. A member's agent presents the access token of a connection that the member approved ([[#Connecting with OAuth]]) or a personal access token issued in the app.

```mermaid
flowchart TD
    R[Request to /mcp] --> H{Authorization header?}
    H -- none --> Pub{A call of the health tool?}
    Pub -- yes --> PubOk[Answered]
    Pub -- no --> Ch[401 with WWW-Authenticate: where an assistant asks]
    H -- Bearer token --> T{A personal token or a connection's access token: known, not expired, not ended, member exists?}
    T -- no --> G{Failure counted: address over its limit?}
    G -- yes --> W[429 with Retry-After]
    G -- no --> U[401 invalid_token, one answer for every case]
    T -- yes --> M[This member in the context]
    M --> P{Policy: household on, tool not switched off, tool on the token, read-write or a reading tool}
    P -- no, or the limits cannot be read --> X[Hidden from tools/list; a call is refused with its reason]
    P -- yes --> Pipe[Shared request pipeline, as the member]
```

- **The carrier** is `Authorization: Bearer <token>`, read at `/mcp` only and checked before any MCP message is read. The HTTP API never honours a token, and `/mcp` never honours the session cookie. So an operation marked `x-mcp: false` is out of an agent's reach and not merely out of its tool list; as a second barrier, the pipeline drops an identity that came from a token on every such operation, whether or not it needs a member. The token reader is one more [[tenancy#Identity carriers|identity carrier]]: below it, a request is handled as a browser's is ([[tenancy#The one household]]). How a token is stored is in [[tenancy#Agent tokens]].
- **A token that does not work** (unknown, malformed, expired, revoked, or of a member who is gone) gets HTTP 401 with `WWW-Authenticate: Bearer error="invalid_token"`, followed by the same `resource_metadata` and `scope` as a request without a header (not on a `public` demo), and code `invalid_token`, the same answer in every case. Failures are counted per network address ([[tenancy#Agent tokens]]); past the limit a failed use gets 429 `too_many_requests` with `Retry-After`. A valid token is accepted whatever its address has done.
- **Without a header** the answer is HTTP 401 `not_signed_in` with `WWW-Authenticate: Bearer resource_metadata="<origin>/.well-known/oauth-protected-resource/mcp", scope="read write"`, which is how an assistant finds where to ask. `initialize` and `tools/list` are refused this way too. One call still passes: a POST of at most 4 KiB that calls a public tool, which today is only `get_health`. On a `public` demo nothing is asked for, and a request without a header passes as before.
- **The token is looked up again on every tool call**, so revoking it or removing the member stops the very next call.
- **The tool policy** is the production implementation of the server's policy hook (`AgentPolicy` in `backend/internal/service/agentpolicy.go`). A tool is available when agent access is on for the household, the household has not switched the tool off, the token holds the tool, and the token is read and write or the tool only reads. The household's limits are read once per request and never kept longer, so a switch acts on existing tokens at once. A tool that is not available is left out of `tools/list`, and a call to it is a tool result with the reason: `agent_access_off`, `tool_disabled` or `tool_not_on_token`. **It fails closed:** when the limits or the token's tools cannot be read, the tool is hidden, a call to it answers `unavailable` (nothing was done; try again in a moment), and one Error is logged per request.
- **Reading or changing, and the groups, come from the contract.** A `GET` operation reads; any other changes something unless it carries `x-mcp-read-only: true` (the schedule preview; never allowed on a `DELETE`). Every tool that needs a member carries `x-mcp-group`, one of the root `x-mcp-groups` (`reading`, `tasks`, `things`, `you`); `mcpgen` fails on a missing or unknown group. It sets the MCP read-only and destructive hints and, with `-catalog`, writes the catalogue the app shows (`backend/internal/toolcatalog/catalog_gen.go`), which `GET /api/v1/agent-settings` returns in display order.
- **Attribution.** A tool call is the member's action through the same services: the same per-member limits, the same [[live-updates#Real-time events|live events]], the same [[product#Principles|no-blame rule]] on every result.

### Connecting with OAuth

An assistant that is given only the server's address connects through the server's own authorization server ([[product#Connecting an assistant]]). The rules follow the MCP authorization specification, version 2026-07-28: OAuth 2.1 with PKCE (S256 only), protected resource metadata (RFC 9728), server metadata (RFC 8414), resource indicators (RFC 8707), the issuer in the answer (RFC 9207), Client ID Metadata Documents, loopback redirects on any port (RFC 8252) and revocation (RFC 7009). Dynamic registration (RFC 7591) is deprecated in that version and is kept because many clients still need it.

```mermaid
sequenceDiagram
    participant A as Assistant
    participant B as Member's browser
    participant S as Server
    A->>S: POST /mcp without a token
    S-->>A: 401, WWW-Authenticate with resource_metadata
    A->>S: GET /.well-known/oauth-protected-resource/mcp, then /.well-known/oauth-authorization-server
    opt no metadata document of its own
        A->>S: POST /oauth/register
        S-->>A: a client_id that holds the description
    end
    A->>B: opens /oauth/authorize with a PKCE challenge
    B->>S: email and password, then the code of two-step sign-in
    S->>S: reads the client's metadata document, if its client_id is an address
    B->>S: approve or refuse
    S-->>B: a page that moves on to the client's redirect address, with a code
    A->>S: POST /oauth/token with the code and the verifier
    S-->>A: access token (1 hour) and refresh token (works once)
    A->>S: POST /mcp with the access token
```

- **The paths** are outside the OpenAPI contract and are served by `backend/internal/oauthweb/`: `/.well-known/oauth-protected-resource` (also with `/mcp` after it), `/.well-known/oauth-authorization-server`, `/oauth/authorize` (GET shows the page, POST takes its steps), `/oauth/register`, `/oauth/token` (the `authorization_code` and `refresh_token` grants) and `/oauth/revoke`. Any other `/oauth` path answers 404, and a POST body is at most 16 KiB. The public address in the metadata comes from `HOMEGANIZR_PUBLIC_WEB_ORIGIN`, never from the request.
- **Clients are public**: no client secret. A client is known in one of two ways. Its `client_id` is the https address of its metadata document; or it registers, and the server stores nothing: the `client_id` it gets back is `hgc_` followed by the encoded name and redirect addresses. That value is not signed. It needs no signature, because it claims nothing the page does not show as unchecked, and a code is only ever sent to a redirect address inside it.
- **Redirect addresses**: https, or http on this computer with any port; an exact match otherwise; no fragment and no user part; a host in ASCII without an escaped letter, so a look-alike host is refused. A redirect to an app's own scheme is refused.
- **A metadata document is read only after a full sign-in** on the page (`backend/internal/oauthclient/`), so a stranger cannot make the server send requests: https on port 443, a host name and not an address, public addresses only (checked when the connection is made), no proxy, no redirect, 5 seconds, 10 KiB. It must name the same `client_id`. A document that cannot be read ends the approval.
- **The page** ([[tenancy#Connections of assistants]] for what is stored) is plain HTML without script. It sends a strict `Content-Security-Policy` (`default-src 'none'`, `form-action 'self'`, `frame-ancestors 'none'`), `X-Frame-Options: DENY` and `no-store`. A POST from another site is refused. An approval is bound to the browser by the cookie `__Host-homeganizr_connect` (HttpOnly, SameSite=Strict) and a value in the page; both are needed. The way back to the client is a page with a `Refresh` header and a link, not a redirect status, because browsers apply `form-action` to a redirect after a form.
- **Scopes** are `read` and `write`; `write` includes reading. A request that names no known scope is shown as asking for both. The member can give less than asked.
- **Tokens.** An access token lasts 1 hour. A refresh token works once and brings a new pair. The one used last brings the same pair again for 1 minute, in case an answer was lost; after that minute it ends the connection, as any older one does at any time, and as a code used twice does. A code lasts 1 minute, an approval page 10 minutes.
- **At `/mcp`** an access token is a second [[tenancy#Identity carriers|identity carrier]] beside the personal token, with the same policy and the same single 401 answer. An access token that just ran out is not counted as a failure; a wrong code, verifier, client, refresh token or access token is, in the limit of [[tenancy#Agent tokens]].
- **Left out:** CORS for clients that run in a browser page, OpenID discovery, step-up with `insufficient_scope` (a refused tool says so in its result), confidential clients, a cache of metadata documents, logos.
- **Known limits.** In a home whose own devices have public IPv6 addresses, the reading of a metadata document can reach such a device over https; only a signed-in member can cause it, and nothing of the answer is shown unless it is a valid document (accepted on the security reviewer's advice). Two approval pages open in one browser: signing in on the second ends the first.

### The page of connection instructions

The server serves `/mcp-setup.md`, a Markdown page that a member gives to their agent so that it knows how to connect (owner's request, 2026-12-30). Where the app links to it is in [[product#Tokens]].

- It is public and needs no sign-in. It is the same for every caller.
- It gives the address of `/mcp`, built from `HOMEGANIZR_PUBLIC_WEB_ORIGIN` and never from the request's `Host` header, and the streamable HTTP transport. It names OAuth first: give the client the address and approve it in the browser. The token in the header `Authorization: Bearer <token>` comes second, for a client without OAuth, with where a member creates one. It says that there is no `x-api-key` header and what the 401 answers mean. Its examples carry a placeholder in place of the token.
- It holds no token, no secret and nothing about the household or its members: only the address and the server's version. A test checks this.
- It is not in the OpenAPI contract, like `/mcp` itself. It is sent with `no-cache` and an `ETag`.
- In development `mise run dev` passes it on to the backend.
- An app newer than its server copies a link that the server does not have yet.

### Pointing a client at a local server

The address is `/mcp` on the app's own origin: Me ("Agents") shows it, and in development `mise run dev` passes `/mcp` on to the backend. With a client that knows OAuth, give it the address only, for example `claude mcp add --transport http homeganizr <origin>/mcp`, and approve it in the browser. Otherwise create a token on Me and give the client the address, the streamable HTTP transport and the header `Authorization: Bearer <token>`.

## Files from an agent

An operation that takes a file, such as a picture ([[places#Pictures]]), has a tool whose argument is the file as base64. The contract gives the largest size with `x-mcp-max-bytes`; for a picture it is 750,000 bytes. The limit is low because the endpoint's body limit applies to every call, including one without a token. No tool returns a file.
