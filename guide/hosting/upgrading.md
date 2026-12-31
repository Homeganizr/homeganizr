---
title: Upgrades
summary: Move from one release to the next.
weight: 7
---

# Upgrades

An upgrade stops the app for a short time.

1. Read the notes below for your versions.
2. Make a backup. In `deploy/`, run `docker compose run --rm backup now`.
3. Get the files of the new release. In the repository folder, run `git fetch --tags` and `git checkout v1.2.3`. Your `.env` stays.
4. Set `HOMEGANIZR_IMAGE_TAG` in `deploy/.env` to the new version.
5. In `deploy/`, run:

```sh
docker compose stop homeganizr
docker compose pull
docker compose up -d
docker compose ps
```

The database changes run first. The app starts only when they end well. If they fail, run `docker compose logs migrate` to see why.

An upgrade can hold several database changes. As soon as one of them has succeeded, the earlier version refuses the database. So after a failed upgrade, you can set the earlier version again and run `docker compose up -d`, but it works only if no change succeeded.

## Go back to the earlier version

To go back after a change succeeded, you must restore the backup that you made before the upgrade.

1. Check that the dump and the `pictures/` folder are in the backup folder, and that you have a copy of them on another computer.
2. Get the files of the earlier release with `git checkout`, and set `HOMEGANIZR_IMAGE_TAG` in `deploy/.env` to the earlier version.
3. In `deploy/`, run `docker compose down -v`. This deletes the database and the pictures on the server. The backup folder stays.
4. Follow the steps of "Restore" in [Backups](backups.md), from step 3.

## Notes for specific versions

- Version `0.0.2` is faulty. Do not upgrade to it. Go from `0.0.1` to `0.0.3` or later. If your server is already on `0.0.2`, the same upgrade repairs it. A server that was first installed with `0.0.2` upgrades normally.
- Version `0.0.10` needs app `0.0.10` or later on phones and tablets. Update the apps first, or members see "This app is too old for the server".
  - This upgrade erases for good the name and the email address of every person who was removed or who deleted their account, and every withdrawn invite. Only the backup that you make before the upgrade still holds them.
  - Your reverse proxy must pass `/oauth/` and `/.well-known/oauth-*` to the app without a password of its own, as it does for `/mcp`. See [Reverse proxy](reverse-proxy.md).
  - A program that called `/mcp` without a token now gets the answer 401. Agents that send a token work as before.
- Version `0.0.7` needs app `0.0.7` or later on phones and tablets. Update the apps first, or members see "This app is too old for the server".
- A server installed with `0.0.5` or earlier keeps working with its old files, and counts limits in memory. To keep the counts after a restart, use the new `compose.yaml`, or add `HOMEGANIZR_VALKEY_URL: redis://homeganizr-valkey:6379/0` to the environment of the `homeganizr` service.
