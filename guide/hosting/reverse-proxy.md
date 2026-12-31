---
title: Reverse proxy
summary: What your reverse proxy must do for the app.
weight: 4
---

# Reverse proxy

The app publishes no port on your computer. Your reverse proxy reaches it over a Docker network that already exists. Put its name in `HOMEGANIZR_PROXY_NETWORK`. To list the networks, run `docker network ls`.

Set the proxy up like this:

- Send requests to `http://homeganizr:8080`.
- Serve your public address over HTTPS only.
- Pass the `Host` and `Origin` headers without changes. Add the visitor address to `X-Forwarded-For`.
- Allow the WebSocket upgrade (a connection that stays open) on `/api/v1/live`. Keep a silent connection open for more than 30 seconds.
- Pass `/mcp` with its `Authorization` header. Do not add the proxy's own password on this path.
- Let `/mcp-setup.md` through without the proxy's own password too. It is a public page that tells an agent how to connect, and it holds no secret.
- Allow request bodies of about 11 MB and requests of up to 3 minutes on the picture paths, under `/api/v1/places/` and `/api/v1/items/`.
- Turn on gzip or Brotli compression, also for `text/javascript`, `application/wasm`, `application/json` and `font/ttf`.
- Pass `ETag`, `If-None-Match` and `Content-Security-Policy` without changes. Add no cache rules of your own.

## Connected assistants

Members connect an AI assistant on a page of your server. Do this in the proxy, so that it works:

- Let `/oauth/` and `/.well-known/oauth-` through without the proxy's own password. Assistants call these addresses, and members open the page there. If another program answers under `/.well-known/`, for example for certificates, pass only the paths that start with `/.well-known/oauth-` to the app.
- Set `HOMEGANIZR_PUBLIC_WEB_ORIGIN` to the address that members use. The app gives this address to assistants, whatever the request says.
- Do not add a `Content-Security-Policy` or a `Refresh` header of your own.
- Let the app open HTTPS connections to the internet. Some assistants describe themselves on a website of their own, and the app reads it when a member connects one. The app refuses private addresses for this, so it does not read from your own network. One exception: a device of yours that has a public IPv6 address counts as the internet. Without a way out, these assistants cannot connect. The others can.

## Trusted proxies

`HOMEGANIZR_HTTP_TRUSTED_PROXIES` names the addresses that belong to your proxy. The app then knows the real address of each visitor. You can use the subnet of the proxy network:

```sh
docker network inspect <network> --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}'
```

You can also use the address of the proxy container alone. That is stricter, but the address can change when you make the container again. If you use the subnet, put only the proxy and the services that it serves on that network. If there are two subnets, write both with a comma between them.

## Safety

The logs of your proxy can hold the words that members search for. Treat these logs as household data. If your server is on the public internet, also limit the request rate in the proxy.
