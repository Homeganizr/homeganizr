---
title: Agents
summary: Let an AI assistant or a script use the house as you.
weight: 16
---

# Agents

An agent is an AI assistant or a script. It connects with MCP (Model Context Protocol, a standard way for assistants to use apps). It needs a token. A token is a secret text that lets the agent act as you.

## Make a token

1. Open "Me" and go to "Agents".
2. Under "New token", type a "Name" for the agent.
3. Under "What it can do", choose "Read-only" or "Read and write".
4. Under "Good for", choose "30 days", "90 days" or "1 year".
5. If you want, press "Choose tools" to allow fewer actions.
6. Type your password and press "Create token".
7. Copy the token and the "Address for the agent". Give both to your agent.

The app shows the token only once. If you lose it, revoke it and make a new one. You can have 10 active tokens. You cannot change a token after you make it.

## Tell your agent how to connect

Your server has a page that tells an agent how to connect. In "Agents", press "Copy link" and give the link to your agent. In a browser you can also press "Open the page" to read it.

The page says to use the address of your server with `/mcp` at the end, and to send the token in a header: `Authorization: Bearer`, then the token. Your server does not use OAuth or an API key header. The page holds no token. You still give the token to your agent yourself.

## What an agent can do

An agent can read your tasks, places, items and lists, and the members. With "Read and write" it can also do what you do on those screens: add, change and delete tasks, places and items; mark a task done, discard it, undo that, pause it and resume it; tick steps; change the quantity of an item; move and reorder places and items; set and remove pictures. It can also change your name, colour, language and time format.

An agent cannot sign in, change your password or email, manage members or devices, make tokens or change the household settings.

## Revoke a token

Press "Revoke" next to the token, then "Revoke token" to confirm. It stops working at once. You cannot undo this.

## Limits set by the owner

On "House", the owner can turn "Agents can use the household" off, or press "Choose allowed tools" to turn single tools off. This acts at once on every token.
