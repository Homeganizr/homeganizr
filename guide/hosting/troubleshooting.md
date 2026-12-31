---
title: When something goes wrong
summary: Common problems and where to look.
weight: 10
---

# When something goes wrong

Start with these two commands in `deploy/`:

```sh
docker compose ps
docker compose logs homeganizr
```

| Problem | What to look at |
|---|---|
| The app restarts again and again | The log names the setting that is wrong. |
| Nothing starts | Run `docker compose logs preflight`. It lists each bad password, proxy value or backup folder. |
| The app does not start after an upgrade | Run `docker compose logs migrate`. It says which database change failed. See [Upgrades](upgrading.md). |
| `postgres` is unhealthy on the first start | Run `docker compose logs postgres`. See [Install](install.md) before you delete anything. |
| You cannot find the setup code | Look for `setup_code` in the log. A restart makes a new one. If you chose a code, it is not in the log. |
| Emails do not arrive | Check the [email settings](email.md) and the log of your mail server. |
| Changes of others show only after a reload | The proxy does not pass the WebSocket on `/api/v1/live`. |
| Everyone is asked to wait at sign-in | `HOMEGANIZR_HTTP_TRUSTED_PROXIES` does not name your proxy. |
| "The server did not accept a picture this large." | Raise the request size limit of the proxy to 11 MB. |
| The phone says it does not trust the certificate | Use a public certificate. See [Phone apps](phone-apps.md). |
| The `backup` service is unhealthy | Run `docker compose logs backup`. Before the household exists, this is normal. |
| You forgot the owner's password | Use "Forgot your password?" on the sign-in screen. It needs working email. |

To read the database directly, run `docker compose exec postgres psql -U postgres -d homeganizr`. Do not change data there unless you know what you do.
