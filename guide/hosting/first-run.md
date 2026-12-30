---
title: First run
summary: Create the household with the setup code.
weight: 3
---

# First run

A new server has no account. The first person who opens it creates the household and becomes the owner. A setup code makes sure that this person is you.

1. Read the code. Look for the line that contains `setup_code`.

```sh
docker compose logs homeganizr
```

2. Open your address, for example `https://homeganizr.example`.
3. Type the code, your name, your email and a password of 10 to 256 characters.
4. Look at the time zone and the language. Change them if you must.
5. Press "Create household".

The server makes a new code each time it starts without a household. You can choose your own code in `HOMEGANIZR_SETUP_CODE` (12 to 256 characters). Then the log does not show it. After the household exists, the code has no effect.

Type your email with care. The server does not confirm it by email, and it sends password links there.

Do the first run soon. Until then, everyone who reaches the address sees the setup screen.

Invite the other members from the [House screen](../using/house.md).
