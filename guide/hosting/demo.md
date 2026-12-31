---
title: Demo server
summary: Run a server that people can try, and that puts itself back to how it began.
weight: 11
---

# Demo server

A demo server holds a household that the server makes up: three people, their rooms, things and tasks. Visitors sign in and try the app. At a set time, everything goes back to how it began.

Most people do not need this. Your own household never runs on a demo server.

## Two kinds

| Value of `HOMEGANIZR_DEMO_MODE` | For | What visitors can do |
|---|---|---|
| `store` | One visitor at a time that you give the sign-in to, such as the reviewer of an app store | Everything, also deleting an account. The next reset repairs it. |
| `public` | Anyone | Everything that does not disturb the other visitors. |

Both kinds show a line on every screen that says when everything goes back to how it began. Neither kind sends any email: the server drops each one and writes a line in its log. Invites and password links therefore do not arrive.

A `public` demo refuses these actions, and the app says why:

- Change the password or the email, delete the account, sign out other devices.
- Invite or remove people, make someone else the owner.
- Change the settings of the household or of its agents, make an access token.
- Add a picture.

Visitors of a `public` demo can write text in tasks, places and things, and every other visitor sees it until the next reset. The sign-in screen shows the email and the password to everybody.

## Before you start

- Demo mode is not in version `0.0.9` or earlier. An earlier server ignores these settings and starts as a normal server.
- Run the demo on another computer than the server of your own household, with a new, empty database. On one computer, a second copy of the stack in another folder is the same stack: it uses the same database and replaces the server that runs.
- A server with `HOMEGANIZR_DEMO_MODE` does not start on a database that holds a normal household. It changes nothing there, and its log says why.
- A server without `HOMEGANIZR_DEMO_MODE` does not start on the database of a demo, because anyone may know that sign-in. To make a normal server of it, start with a new, empty database.

## Set it up

1. Install a server on that computer. See [Install](install.md). The stack asks for the mail settings, but a demo does not use them. Put any valid value there, such as `localhost:25`.
2. Put this in a file `compose.override.yaml` next to `compose.yaml`:

   ```yaml
   services:
     homeganizr:
       environment:
         HOMEGANIZR_DEMO_MODE: public
         HOMEGANIZR_DEMO_OWNER_EMAIL: owner@example.com
         HOMEGANIZR_DEMO_MEMBER_EMAIL: member@example.com
         HOMEGANIZR_DEMO_PASSWORD: ${HOMEGANIZR_DEMO_PASSWORD:?set it in .env}
   ```

3. Put `HOMEGANIZR_DEMO_PASSWORD` in `.env`. Use a password that you use nowhere else.
4. Run `docker compose up -d`.

There is no first run and no setup code. Sign in with the first email as the owner of the household, or with the second as another member. The password is the same for both.

## Settings

| Setting | Default | Meaning |
|---|---|---|
| `HOMEGANIZR_DEMO_MODE` | empty | `store` or `public`. Empty: a normal server, and the other settings here have no effect. |
| `HOMEGANIZR_DEMO_RESET_INTERVAL` | `24h` | How often everything goes back to how it began, at least `1m`. |
| `HOMEGANIZR_DEMO_OWNER_EMAIL` | Required for a demo | Email to sign in as the owner. |
| `HOMEGANIZR_DEMO_MEMBER_EMAIL` | Required for a demo | Email to sign in as another member. It must be a different one. |
| `HOMEGANIZR_DEMO_PASSWORD` | Required for a demo | Password of both, 10 to 256 characters. |

## The reset

The server also resets the demo each time it starts. A reset signs everybody out and removes everything that visitors made, pictures and access tokens included.

The limits on wrong sign-in tries work as on any server. Since visitors share the accounts, somebody who types many wrong passwords can pause the sign-in for the others, for up to an hour. If that happens often, raise `HOMEGANIZR_SIGN_IN_EMAIL_LIMIT`. See [Settings](settings.md).

## What one visitor of a public demo can do

So that one visitor cannot use up what everybody shares, a `public` server also counts by network address. One address can sign in 20 times an hour on new devices and keep 20 windows open at the same time, and the limits on changes count for each address instead of for each member. If your server is behind a reverse proxy, set `HOMEGANIZR_HTTP_TRUSTED_PROXIES`. Without it, all visitors have the address of the proxy and share these limits.

This does not stop somebody who has many addresses. Such a person can still fill the demo or sign visitors out, until the next reset. A visitor can also change the names, the language and the time format of the shared accounts, and everybody who uses that account sees it until the reset.
