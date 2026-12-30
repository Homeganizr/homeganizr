---
title: Upgrades
summary: Move from one release to the next.
weight: 7
---

# Upgrades

An upgrade stops the app for a short time.

1. Read the notes below for your versions.
2. Make a backup: `docker compose run --rm backup now`.
3. Get the files of the new release. In the repository folder, run `git fetch --tags` and `git checkout v1.2.3`. Your `.env` stays.
4. Set `HOMEGANIZR_IMAGE_TAG` in `deploy/.env` to the new version.
5. In `deploy/`, run:

```sh
docker compose stop homeganizr
docker compose pull
docker compose up -d
docker compose ps
```

The database changes run first. The app starts only when they end well. If they fail, set the earlier version again and run `docker compose up -d`.

After a successful upgrade, the earlier version refuses the database. To go back, you must restore the backup that you made before the upgrade. See [Backups](backups.md).

## Notes for specific versions

- Version `0.0.2` is faulty. Do not upgrade to it. Go from `0.0.1` to `0.0.3` or later. If your server is already on `0.0.2`, the same upgrade repairs it. A server that was first installed with `0.0.2` upgrades normally.
- Version `0.0.7` needs app `0.0.7` or later on phones and tablets. Update the apps first, or members see "This app is too old for the server".
- A server installed with `0.0.5` or earlier keeps working with its old files, and counts limits in memory. To keep the counts after a restart, use the new `compose.yaml`, or add `HOMEGANIZR_VALKEY_URL: redis://homeganizr-valkey:6379/0` to the environment of the `homeganizr` service.
