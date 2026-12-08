---
title: Model Context Protocol
tags:
  - architecture
---

# Model Context Protocol

Status: The tool catalogue and public health tool work. Household tool calls require member authentication, which is planned for MCP.

Part of [[architecture]]. See [[product#Agent access]] for the member-facing specification.

## Agent access (MCP)

The backend serves MCP over streamable HTTP at `/mcp` using the official Go SDK. The tool catalogue comes from the OpenAPI contract.

- **Generated from the contract.** A generator (`backend/tools/mcpgen`, run by `mise run generate`) reads `api/openapi.yaml` and produces one MCP tool per operation: its name from the `operationId` converted to snake_case, its description from the summary and description, its input schema from the parameters and request body, without read-only properties. A generated tool is data, not logic: at run time each call is turned into the operation's HTTP request and sent through the request pipeline, which is the only way the MCP code can reach an operation.
- The generator skips operations marked `x-mcp: false`, including sign-in, household confirmation, the live upgrade, invite and member administration, and deleting a task ([[product#Deleting]]); listing, pausing and resuming tasks have their tools (`list_tasks`, `pause_task`, `resume_task`). `mise run check-generated` catches output out of step with the contract.
- Tool calls use the [[architecture#Layers|shared request pipeline]] for operation checks, validation, binding and handler dispatch. The service still enforces domain rules.
- Each tool call gets its own request id; the id of the HTTP request that carried it is logged beside it as `parent_request_id`. A call logs one Info line when it completes, with the tool, the outcome and the duration, and never its arguments or its result. The server is stateless, so a session's opening (`initialize` or `server/discover`) is logged as `mcp session opened` and there is no closing to log. An MCP method that fails inside the server logs an Error, `mcp method failed`. A transport failure is logged at Error once, by the SDK through our logger; our own line for it is at Debug.
- A panic in an MCP method is recovered, logged and counted through the shared recovery code. A dispatched tool reports failures in its tool result. Pipeline responses with status 400 or 413 become `invalid_arguments`. A 422 keeps the API error code. JSON-RPC method and protocol errors use the protocol error response.
- A tool result that is a JSON object is returned as structured content; a list is returned as text only.
- One deliberate difference: an unknown argument name is refused over MCP, so the published input schema stays truthful, while HTTP ignores an unknown query parameter.
- Each tool is bound to its operation: a call whose path arguments would route to a different operation is refused, path values are escaped so they stay one segment, and `mcpgen` fails when a templated path could be shadowed by a sibling route.
- `/mcp` accepts one message per request. Batches receive the dedicated HTTP 400 refusal before SDK negotiation. Empty bodies, body limits, and HTTP or MCP negotiation failures use the applicable transport response.
- For a single message that reaches JSON-RPC validation, invalid JSON or UTF-8 returns HTTP 400 with code `-32700` and a null id. An invalid JSON-RPC envelope returns HTTP 400 with code `-32600` and the request id when it can be read, or a null id otherwise. An unknown method call returns code `-32601` with the request id, using HTTP 400 for legacy MCP versions and HTTP 404 from `2026-07-28`. The protocol errors use fixed English text.
- `mise run generate` generates the test fixture from `backend/tools/mcpgen/testdata/spec.yaml`. The MCP tests compare selected HTTP and MCP operation refusals. Transport tests cover MCP-specific behaviour.

## Member access

Planned rule for tokens (orchestrator's decision, 2026-12-08, from the security review): a personal access token will be honoured on `/mcp` only, never on the HTTP API, so an operation marked `x-mcp: false`, such as deleting a task, stays out of an agent's reach and not merely out of its tool list.


The running server uses the default tool policy and lists the generated tools. The public health tool can be called. Calls that require a member return `not_signed_in`. The shared pipeline resolves identities after operation checks, and the synthetic HTTP requests made by MCP carry no session cookie.

The planned member carrier is a personal access token issued in the app. The token identifies one member of one household, so [[tenancy#Households and tenancy|tenant context and row-level security]] apply as for a browser request. The app will show the token once, store its hash and let the member revoke it. OAuth for hosted agent clients belongs to the planned cloud version.

The MCP server has a tool-policy hook. Production household settings and a policy backed by those settings are planned. A configured policy hides disabled tools and refuses their calls, including when a decision cannot be read.

The app's [[product#Principles|no-blame rule]] applies to MCP results. Member writes will use the same services and publish the same [[live-updates#Real-time events|live events]] as the app.
