# Connect an AI agent to Homeganizr

Homeganizr is a household app for tasks and things. This server has an MCP endpoint. An agent uses it to act as one member of the household.

This page is for the agent. It holds no secret.

## The connection

- MCP address: `{{address}}`
- Transport: streamable HTTP.
- Authentication: the HTTP header `Authorization: Bearer <YOUR_TOKEN>`.
- This is not OAuth. Do not start an OAuth sign-in.
- Do not use an `x-api-key` header.
- Server version: `{{version}}`

## Get a token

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

## Configure the client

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

## What a token can do

- A token can be read-only. It then cannot change anything.
- A token can be limited to some tools.
- The household can switch a tool off, or switch off all agent access.
- `tools/list` shows only the tools that this token can use now.
- A call to another tool is refused with its reason: `agent_access_off`, `tool_disabled` or `tool_not_on_token`. Tell your person. Do not try to get around it.

## Errors

- `401` with code `invalid_token`: the token does not work. It is wrong, expired or revoked, or its member left the household. The answer is the same in all these cases. Ask your person for a new token. Do not retry with the same one.
- `429` with code `too_many_requests`: wait the number of seconds in the `Retry-After` header.
- Code `not_signed_in`: the request had no token. Without a token only the health check works.
