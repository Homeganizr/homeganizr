---
title: Install
summary: Get the files, fill in the settings and start the server.
weight: 2
---

# Install

1. Get the files. Replace `1.2.3` with the release that you want. You find the releases as tags in the repository.

```sh
git clone https://github.com/homeganizr/homeganizr.git
cd homeganizr
git checkout v1.2.3
cd deploy
```

2. Copy the settings file and protect it.

```sh
cp .env.example .env
chmod 600 .env
```

3. Make the backup folder. The backup runs as user number 999.

```sh
sudo install -d -o 999 -g 999 -m 700 /var/backups/homeganizr
```

4. Edit `.env`. Fill in each empty value that is required. Each one has a comment above it. Run `openssl rand -hex 32` once for each of the three database passwords. They must be different. See [Settings](settings.md).

5. Set up your [reverse proxy](reverse-proxy.md) and your [email](email.md).

6. Start the stack.

```sh
docker compose up -d
docker compose ps
```

Run `docker compose ps` after each start. The first command reports success even when the app refuses a setting and restarts again and again. If it does, run `docker compose logs homeganizr`. The log names the setting that is wrong.

If the very first start fails and the server holds no data yet, fix `.env`, run `docker compose down -v` and start again. The option `-v` deletes the data. Never use it on a server that you already use.

Then do the [first run](first-run.md).
