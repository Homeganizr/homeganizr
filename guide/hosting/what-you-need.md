---
title: What you need
summary: The computer, names and accounts that a server needs.
weight: 1
---

# What you need

Homeganizr runs on your own computer as a set of containers (small isolated programs). Docker Compose is the tool that starts them together.

You need:

- A computer that stays on, with Docker and Docker Compose.
- Git, to get the files.
- A domain name, for example `homeganizr.example`, that points to your reverse proxy.
- A reverse proxy (a program that receives web requests and passes them on) that runs in Docker on the same computer, for example Caddy, Traefik or Nginx Proxy Manager. It gives the app HTTPS (encrypted web traffic).
- A mail server that you can send through with SMTP (the standard way to send email). The server sends invites and password links with it.
- A folder for backups, on another disk if you can.

The stack holds the app, a PostgreSQL database, Valkey (a small store that counts wrong password tries) and a nightly backup. It holds no reverse proxy and no mail server.

One server holds one household of up to five people.
