# Connect an AI agent to Homeganizr

Homeganizr is a household app for tasks and things. This server has an MCP endpoint. An agent uses it to act as one member of the household.

This page is for the agent. It holds no secret.

## The connection

- MCP address: `{{address}}`
- Transport: streamable HTTP.
- Authentication: OAuth, or an access token that your person makes. Try OAuth first.
- Do not use an `x-api-key` header.
- Server version: `{{version}}`

## Connect with OAuth

Give your MCP client the address above and nothing else. The client does the rest:

1. It calls the address without a token. The server answers `401` and says where to authorize.
2. It opens a page of this server in a browser. Your person signs in there and approves.
3. It gets an access token and a refresh token, and uses them by itself.

Your person decides if you can only read, or also change things. Never ask for their password or for a code: only the page needs them.

For the author of a client: the server follows the authorization part of MCP 2026-07-28.

- The documents are at `/.well-known/oauth-protected-resource/mcp` and `/.well-known/oauth-authorization-server`.
- Clients are public. PKCE with `S256` is required. The client is known by a Client ID Metadata Document or by dynamic registration.
- A redirect address is `https`, or `http` on `localhost`, `127.0.0.1` or `[::1]`, there with any port.
- The scopes are `read` and `write`. An access token works for one hour. A refresh token works once.

### Claude Code, command line

```sh
claude mcp add --transport http homeganizr {{address}}
```

Then run `/mcp` in Claude Code, choose `homeganizr` and authenticate.

## Connect with an access token

Use this if your client cannot do OAuth, or if you are a script. The token goes in the HTTP header `Authorization: Bearer <YOUR_TOKEN>`.

The agent cannot make a token. Ask your person for one. They make it like this:

1. Sign in to Homeganizr at <{{me}}>.
2. On the "Me" screen, find the panel "Agents".
3. Fill in "New token": a name, read-only or read and write, the tools, and how long it works.
4. Copy the token. It is shown once. It starts with `hgz_`.

## Keep the token safe

- The token acts as your person. Treat it like a password.
- Do not write it into a file that is shared or committed to a repository.
- Do not repeat it in your answers, in logs or in messages to others.
- Keep it in an environment variable or in the secret store of your client.

## Configure a client with an access token

Where an example shows `<YOUR_TOKEN>`, put the token. The server name `homeganizr` is your choice.

### A JSON `mcpServers` entry

Many clients use this shape. The names of the keys differ between clients, so check the documentation of yours.

```json
{
  "mcpServers": {
    "homeganizr": {
      "type": "http",
      "url": "{{address}}",
      "headers": {
        "Authorization": "Bearer <YOUR_TOKEN>"
      }
    }
  }
}
```

### Claude Code, command line

Set the environment variable `HOMEGANIZR_TOKEN` to the token first. Do not type the token in the command: the shell keeps its history.

```sh
claude mcp add --transport http homeganizr {{address}} \
  --header "Authorization: Bearer $HOMEGANIZR_TOKEN"
```

The shell puts the token in the command when it runs it. Claude Code then stores it in your own settings.

### Claude Code, a `.mcp.json` file in a project

Other people can read a project file. Put the name of an environment variable in it, not the token:

```json
{
  "mcpServers": {
    "homeganizr": {
      "type": "http",
      "url": "{{address}}",
      "headers": {
        "Authorization": "Bearer ${HOMEGANIZR_TOKEN}"
      }
    }
  }
}
```

## Send requests

- One HTTP request carries one JSON-RPC message. Batches are refused.
- Send each message with `POST`. Send the header `Accept: application/json, text/event-stream`.
- The server keeps no MCP session. Each answer comes in the response to its request.

## What an agent can do

- A token or a connection can be read-only. It then cannot change anything.
- A token can be limited to some tools.
- The household can switch a tool off, or switch off all agent access.
- `tools/list` shows only the tools that you can use now.
- A call to another tool is refused with its reason: `agent_access_off`, `tool_disabled` or `tool_not_on_token`. Tell your person. Do not try to get around it.

## Errors

- `401` with code `invalid_token`: the token does not work. It is wrong, expired or revoked, or its member left the household. The answer is the same in all these cases. With OAuth, use the refresh token once. If that fails too, ask your person to connect you again. With an access token, ask your person for a new one. Do not retry with the same one.
- `401` with code `not_signed_in`: the request had no token. The header `WWW-Authenticate` says where to authorize. Without a token only a call of the tool `get_health` works.
- `429` with code `too_many_requests`: wait the number of seconds in the `Retry-After` header.
