---
title: Backups
summary: What is saved each night and how to restore it.
weight: 8
---

# Backups

The stack saves the database each night at `HOMEGANIZR_BACKUP_TIME` (in UTC) into `HOMEGANIZR_BACKUP_DIR`. The files are named `homeganizr-<time>.dump`. The seven newest stay. Other files in the folder are left alone.

Pictures on disk are copied to `pictures/` in the same folder. Keep the dumps and this folder together. Pictures in an object store are not in the backup. Use the backup of your object store for them.

Make a backup now, in `deploy/`:

```sh
docker compose run --rm backup now
```

Before the household exists, this command fails. That is normal. A dump without a household does not count as a backup.

The service `backup` shows as unhealthy in `docker compose ps` after a failed nightly run. A `backup now` run does not change this state.

A dump holds everything, including the hashes of passwords (scrambled forms of them) and the keys of two-step sign-in as they are. Whoever has the keys can make the codes. Keep it secret and copy it to another computer.

A dump also holds the name and the address of each person who deleted their account, or was removed, after it was made. If you restore such a dump, that person is a member again: remove them again. If they were the owner at that time, they hand the household over first.

## Restore

A restore works only into a new, empty server. It refuses a database that already holds data.

Use the version that made the dump, or a later one. An earlier version refuses the database.

1. Set up the server as in [Install](install.md), with its own `.env`. Do not start it yet.
2. Put the dump and the `pictures/` folder into the backup folder. Give them to user 999: `sudo chown -R 999:999 /var/backups/homeganizr`.
3. Run these commands in `deploy/`. Use the name of your dump file.

```sh
docker compose up -d postgres
docker compose --profile restore run --rm restore homeganizr-<time>.dump
docker compose up -d
```

Test a restore now and then, so that you know that your backups work.
