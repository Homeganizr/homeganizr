---
title: Email
summary: Connect the server to your mail server.
weight: 5
---

# Email

The server needs a mail server. It sends invites, password links and notes about changes of email or password. It does not start without these settings.

| Setting | Value |
|---|---|
| `HOMEGANIZR_SMTP_ADDR` | Host and port, for example `smtp.homeganizr.example:587`. |
| `HOMEGANIZR_SMTP_MODE` | `starttls` (usually port 587) or `tls` (usually port 465). |
| `HOMEGANIZR_SMTP_FROM` | The sender address, without a name. Your mail server must accept it. |
| `HOMEGANIZR_SMTP_USERNAME` | Your login. Leave it empty if your mail server needs none. |
| `HOMEGANIZR_SMTP_PASSWORD` | Set it together with the user name. |
| `HOMEGANIZR_PUBLIC_WEB_ORIGIN` | The address of your app. The links in emails use it. |

The value `mailpit` of the mode is for development on your own computer only.

## Your own certificate authority

The server trusts public certificate authorities only. If your mail server uses a certificate from your own authority, add a file `compose.override.yaml` next to `compose.yaml`:

```yaml
services:
  homeganizr:
    environment:
      SSL_CERT_FILE: /certs/ca.pem
    volumes:
      - /path/to/bundle.pem:/certs/ca.pem:ro
```

The bundle must hold your authority. Then run `docker compose up -d`.
