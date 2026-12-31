---
title: Household data and access
tags:
  - architecture
---

# Household data and access

Status: The one household, the first-run setup, sign-in, the session of the phone app, remembered devices, password reset, places, items, members, invites, agent tokens and connections of assistants are implemented.

Part of [[architecture]]. See [[deployment#Database users]] for operator setup and [[product#People and rooms]] for member behaviour.

## The one household

**One server holds one household** (owner's decision, 2026-12-24). The idea of one server for many households, with strangers signing up, was dropped. Nothing in the code or the database separates households, because there is only one.

- **One row.** The table `household` holds at most one row: its key is the boolean `only_one`, with a check. The row carries the time zone, `roll_forward_at` ([[scheduling#Rolling occurrences forward]]) and the limits for agents ([[#Agent tokens]]).
- **No household column.** No table names a household. A request is identified as a member, and a member is a member of the one household.
- **No row-level security.** The database does not filter rows per request. What protects the data is the sign-in, the owner checks in the services, and the rights of the database role the app uses ([[#Database roles]]).
- **Deleted rows are kept and marked** ([[product#Principles|deletion rule]]): `deleted_at` and `deleted_by`, `removed_at`, `revoked_at`. A removed member is the exception: their row stays, emptied, and their other rows are deleted ([[#Members and invites]], migration `00008_erase_removed_members.sql`). Each query leaves the marked rows out itself, except where it needs the mark: the agent token list and counts, and the removals that clear references. Nothing in the database does it for the query, so a new query that forgets it shows deleted things: reviewers look for this.
- **Migrations.** The first file, `backend/db/migrations/00001_schema.sql`, holds the schema of the first release; what came before that release was folded into it. Released versions are in use, so a migration file that a release contains is never edited, renamed or removed: every later change is a new file ([[architecture#Stack]]). The second file, `00002_task_items.sql`, adds the items of a task ([[scheduling#The items of a task]]), with the grant on `task_items`. The third, `00003_task_places.sql`, moves a task's place into the table `task_places` ([[scheduling#The places of a task]]). The fourth, `00004_task_steps.sql`, adds `task_steps` and `step_ticks` ([[scheduling#The steps of a task]]); in `step_ticks` the application role may read, insert and delete, since an untick removes the row. The fifth, `00005_email_changes.sql`, adds `email_changes` ([[#Changing the email]]); its way back drops the table, which loses only the changes that wait.
- **One instance.** The sign-in limits, the mail queues, the turn of the roll-forward and the live hub are kept in the memory of the process. Run one `serve` process per database.
- **The transactor.** Repositories reach the database only through one helper. A service calls `tx.Do(ctx, func(ctx) error { ... })`; the helper opens a transaction at READ COMMITTED, whatever the server's default, because the advisory locks taken inside it rely on each statement seeing what was committed before it. It puts the transaction in the context, and commits or rolls back. `DoSnapshot` is a read-only transaction at REPEATABLE READ, for reads that need one view. Repository methods take their queries from the transaction in the context and return an error if there is none. Services never import the database driver, and neither services nor handlers may import `internal/store/postgres` (a lint rule refuses it). A transaction opened for a session ends with a check of that session ([[#Signing out everywhere else]]).
- PostgreSQL 15 or later is required; `migrate` and `serve` refuse an older server. The pool's search path is `public, pg_temp`, so a temporary table cannot hide a real one.
- The authenticator runs after routing, per operation, in the shared request pipeline, so HTTP and MCP behave the same: an operation the contract marks as needing a member answers 401 `not_signed_in` without one. The contract validator is given a no-op authentication function; it checks the shape of a request, never who sent it.

### Database roles

Three roles exist. None is created by a migration.

| Role | Development name | What it does | Superuser |
|---|---|---|---|
| Bootstrap | `homeganizr` (the PostgreSQL image's own user) | Creates the two roles below and the database. Backup and restore. In tests it creates and drops the test databases. | Yes |
| Migration role | `homeganizr_owner` | Owns the database and everything in it. Runs `homeganizr migrate`. | No |
| Application role | `homeganizr_app` | Used by `serve`. Owns nothing. | No |

```mermaid
flowchart LR
    B[Bootstrap superuser] -- creates --> O[Migration role]
    B -- creates --> A[Application role]
    B -- creates the database, owned by --> O
    O -- runs the migration, owns the tables --> DB[(Database)]
    A -- serve, with the grants below --> DB
```

- **How they are created.** In development and in CI, the init script `ops/postgres/init/10-roles.sql` creates both roles and gives the database to the migration role. The PostgreSQL image runs it once, when the volume is new. In the production stack `deploy/postgres/init/10-roles.sh` does the same. Anywhere else the operator creates them: [[deployment#Database users]].
- **What the application role may do.** The migration grants it, per table and not per column:

  | Rights | Tables |
  |---|---|
  | Read, insert, update | `household`, `members`, `places`, `items`, `tasks`, `task_items`, `task_places`, `task_steps` |
  | Read, insert, update, delete | `oauth_connections`, `oauth_approvals`, `credentials`, `agent_tokens`, `devices`, `sessions`, `password_resets`, `email_changes`, `invites`, `occurrences`, `picture_erasures`, `two_step`, `second_steps` |
  | Read, insert, delete | `pictures`, `recovery_codes` |

  It cannot delete a row of the first group. In `devices`, `invites` and `agent_tokens` it could, although a removal or a revocation there only marks the row: that is left to the code. Only the removal of a member deletes from `credentials` and `agent_tokens`. It deletes that member's `devices` too, where expiry and the eleventh device also delete. It cannot change the schema.
- **The role's name** is a setting of the migration (`migrate.app-role`, default `homeganizr_app`). The migration fails with a clear message when the role does not exist, and refuses a name that is the migrating user's own.
- **What `serve` refuses.** It does not start when its role could change the schema or reach past its grants: a superuser, or a member of one; a role that can create roles; a member of `pg_write_all_data`, `pg_write_server_files` or `pg_execute_server_program`; the owner of the database, a schema or a table, including through role membership; a role that can create objects in the database or in a schema.
- **What `migrate` refuses.** A PostgreSQL older than 15; a database that is not UTF-8; a missing application role; and a database migrated by another version, with migrations this one does not have. A development database made before the single schema file is in that last case: delete it, create it again and migrate ([[development]]).
- **Tests.** Every test database is owned and migrated by the migration role, not by a superuser, so the tests run with the rights a deployment has. The superuser only creates and drops the test databases.

### Places and items

What members see is in [[places]]. This section is the database side.

**Tables.** `places` holds the tree: `parent_id` is empty only for Home, and there is one Home. `items` holds the things. A delete marks the row (`deleted_at`, `deleted_by`); the application role has no right to delete from either table.

**The tree's rules are in the database too.** The trigger `places_tree` runs before a place is inserted or its parent changes. It refuses a cycle, a path longer than 10, a deleted parent and any move of Home. It takes the places lock itself, so two moves that would make a cycle together cannot both pass, whatever the caller did. Two more triggers refuse a deleted place: `items_current_place` for an item and `tasks_current_place` for a task.

**Deleting a place** (Go code, `PlaceRepository.Delete`, in one transaction) moves the places inside it into its spot one level up, in order, moves its current items to its parent, and moves its tasks to its parent; when the parent is Home, the place is only taken off its tasks, which keep their other places ([[scheduling#The places of a task]]). Deleted items stay with their deleted place.

**Lock order.**

```mermaid
flowchart LR
    P[Places lock] --> T[Tasks lock, for a delete only] --> M[Member row] --> R[Task rows in id order, then the place row, then items]
```

- Every write to a place or an item takes the places advisory lock (`homeganizr.places`) first, a rename included. It waits 2 seconds at most, then answers 503 `unavailable`.
- Deleting a place then takes the tasks lock (`homeganizr.tasks`), since it moves tasks.
- A task write that can add an open task (create, edit, undo) takes the tasks lock, the task row, then the member and place rows it refers to (`FOR KEY SHARE`). Complete and discard do not take the tasks lock: they take the task's row, then the acting member's row. See [[scheduling#Tasks and occurrences]].

**Pictures.** `pictures` holds one row per picture, of a place or of an item, with its `storage_key`, `width` and `height`. The storage key is made by the server and never from anything a member typed. The trigger `pictures_current_thing` refuses a picture of a deleted place or item.

`picture_erasures` is the queue of files to erase. A row is only a file name to delete, and it outlives the picture, the item and the place it came from. An upload puts its file on the list before it writes it (`PlanPicture`). Storing the picture takes it off (trigger `pictures_planned_files`, which refuses a picture whose files were not planned). When a picture row goes, the trigger `pictures_files_to_erase` puts the file back on the list. Deleting a place or an item deletes its picture row (`places_deleted_picture`, `items_deleted_picture`). A job erases the files on the list. A storage call that fails after the database change is therefore tried again by the job, and a file never stays because one call failed.

**Limits.** 2,000 places and 20,000 items. One limiter per member covers the writes to both, kept in memory; the settings are in [[places#Limits]]. A refused request counts against it.

### Sessions

A session is a random 32-byte value; only its SHA-256 is stored. It lasts 30 days after its last use (`last_used_at` is written at most about once an hour), and never more than 90 days after it started: see [[#How long a session lasts, and how many]]. Setting up the household, signing in, joining by invite or choosing a new password issues a new one. For a member with two-step sign-in on, signing in and choosing a new password do not: only the code step does ([[#Two-step sign-in]]). Signing out deletes that one. The web cookie is `__Host-homeganizr_session` with HttpOnly, SameSite=Lax, Path=/ and Secure. When `session.cookie-secure` is turned off, which only the development tasks do, it is `homeganizr_session` without Secure. The reader accepts only the name that matches the setting. The cookie reader ignores the cookie on a state-changing request from another site, so a request that needs a session receives 401 `not_signed_in`. Sign-in, the first-run setup, sign-out and the WebSocket handshake refuse cross-origin requests with 403 `cross_origin`. Expired sessions, expired password reset links and devices unused for 90 days are swept on a timer (`sweep.interval`, default 1h, at least 1m), at start-up and then at each interval, in batches of 1,000. A Warn is logged at start-up when the cookie is insecure.

### Sessions on a phone or a tablet

The app on a phone or a tablet has no browser to keep a cookie. It keeps the same two cookies itself, the session cookie and the devices cookie, and sends them in the `Cookie` header. During the code step it also holds the cookie of [[#Two-step sign-in]], in memory only. The server has no second way in for it: sign-in, sign-out, renewal, the live connection and [[#Signing out everywhere else]] follow the rules above, unchanged. The member-facing rules are in [[product#The app on a phone or a tablet]].

- **Where they are kept.** In the Keychain on iOS and in Android's secure storage, never in the app's ordinary preferences.
- **One server.** What is stored belongs to one server address. The app follows no redirect, so a server cannot send the cookies elsewhere. Before a change of the server address the app tries to sign out of the old server, for 3 seconds at most; the change then erases them whether or not the server answered (from the screen of an app too old for its server, the app does not try: that server refuses its requests, see [[product#The app on a phone or a tablet]]), and nothing typed for one server is sent to another, also when a request was waiting during the change.
- **When they go.** Signing out erases the session. A Keychain item left by an earlier install is erased at the first launch.
- **Backups.** Android puts nothing of the app in a backup or on another device. The Keychain item stays on its device.
- **No `Origin`.** The app sends neither `Origin` nor `Sec-Fetch-Site`. The checks against requests from other sites exist because a browser sends cookies by itself; a request with neither header is not from a browser, passes them, and still needs the session cookie ("Origin" in [[live-updates#Real-time events]]).
- **A release build accepts only an `https` server.**
- **Rejected alternative:** a session token in the answer body, kept by the app. It would put a session within reach of a script in a browser, and it would need a second path through every rule above.

### How long a session lasts, and how many

The member-facing rules are in [[product#Joining and signing in]] ("Staying signed in") and [[product#Devices]]. Orchestrator's decisions, 2026-12-13, taken while the owner was away, for the owner to confirm.

**Two ends, the earlier one wins.**

| End | Length | Pushed back by use? |
|---|---|---|
| Unused | 30 days after the last use | Yes, at each renewal (about once an hour of use) |
| Absolute | 90 days after the session started | Never |

- **The start is when the password, or an emailed link, was last given** on that device (when the code was given, for a member with two-step sign-in on): `sessions.created_at`, which nothing updates. Renewal extends the same row and never issues a new one, so a renewed session keeps its start.
- **Enforced where a session is read, not only where it is written.** `expires_at` is never set past the absolute end, at creation and at each renewal. The lookup that authenticates a request or a socket also refuses, and deletes, a session whose start is more than 90 days old whatever its `expires_at` says.
- **In the code.** The renewal query clamps the new `expires_at` to the row's own `created_at` plus the absolute length, so no caller can write past it. The "Signed in" of the device list takes the absolute end into account as well. The sweep is unchanged and goes by `expires_at` alone: a session past its absolute end that nobody presents again is deleted when its `expires_at` passes, at most 30 days later, and is refused at any use before that. The length has one source, the Go constant, passed to SQL as a parameter; a test fails if SQL writes it as a literal. The session cookie is kept for the lesser of 30 days and what is left of the 90. It is sent again at each renewal by a request and with every accepted live handshake ([[live-updates#Session checks]]).
- **Neither length is a setting.** Both are constants (`SessionLifetime`, `SessionMaxLife`), as the 30 days always were: a self-hoster has nothing to configure (decision). 90 days matches how long a device is remembered ([[#Remembered devices]]).
- **A background refresh of the phone app renews the session too.** With [[product#Notifications]] on, the app reads the tasks in the background, and each read renews as a request does. The app stops these reads 7 days after it was last opened, so an unopened phone's session ends about 37 days after its last opening. Ending it at 30 would need the server to tell these reads from a member's use, which it does not.
- **An open socket keeps a session alive, up to the absolute end.** The timed check of [[live-updates#Session checks]] goes through the same lookup and renews as a request does, at most about once an hour. A connection is closed after 24 hours so that the browser reconnects and receives its cookies again. A window left open is sent `session.ended` within one check interval of the absolute end, or of the unused end if its connection was lost for 30 days.
- **The one operation that replaces a session without a password**, [[#Signing out everywhere else]], gives the new session the start of the one it replaces. No sequence of requests made with a session cookie yields a session that outlives the 90 days of the sign-in it came from. For a member with two-step sign-in on, a password change does the same: the new session keeps the start of the one it replaces, since no code was given.
- **After the absolute end** the device is still remembered (its own 90 days count from its last use), so the member signs in again there on the remembered path, outside every wait.

**How many.** There is no session counter. A member's live sessions are bounded by three rules that already hold ([[#Remembered devices]]): every operation that starts a session attaches a device, a device has at most one session (the unique index on `sessions.device_id`), and a member has at most 10 current devices, counted under the member's row lock when a session starts. Adding a second limit beside these was decided against. [[#Agent tokens]] are not sessions and are counted on their own.

### Remembered devices

The member-facing rules are in [[product#Devices]]. A remembered device answers one problem: the waits of [[#Sign-in limits]] are keyed on things a stranger can spend (an email, a network address), so a stranger could hold a member up. A device that has already signed in holds a secret the stranger does not have, and its tries are counted on that secret instead. Orchestrator's decisions, 2026-12-13, for the owner to confirm.

**The marker.** Every operation that creates a session (the first-run setup, sign-in, joining by invite, choosing a new password, and the code step of [[#Two-step sign-in]] in place of the second and the fourth) also creates or renews a device and hands the browser a marker: a random 32-byte value, of which only the SHA-256 is stored, unique. A marker is never a credential: no operation reads a member from it without the password.

- **The cookie** is `__Host-homeganizr_devices`, HttpOnly, Secure, SameSite=Strict, Path=/, kept 90 days from when it was last written. It is written when a session starts and written again, unchanged, each time the session is renewed (about once an hour of use) and with every accepted live handshake ([[live-updates#Session checks]]), so the browser's copy never runs out before the server's 90 days from the last use; `homeganizr_devices` without Secure when `session.cookie-secure` is off, as for the session cookie, and the reader accepts only the name that matches the setting. It is read by sign-in, by the operations that create a session, to keep the other members' markers when they write theirs, and by the session's renewal, which only sends back what it was given.
- **One browser, several members.** The cookie holds up to five markers, one per member who signed in there, the most recent last; a sixth drops the first. A shared computer therefore remembers each person. Markers that no longer work (a device removed, a password since reset) stay in the cookie until room is needed: when a sixth marker would not fit, the sign-in that has just succeeded looks up which of the presented markers still belong to a current device and drops one that does not before it drops the oldest. That look-up runs only after a right password and only when the cookie is full, so a refused request never runs it. A value that is malformed, too long or holds more than five markers is ignored whole, as if absent.
- **A new value at every sign-in.** A sign-in that succeeds from a remembered device replaces that device's marker, in the row and in the cookie. A copy taken earlier stops working the next time the real device signs in.
- **Never touched on a refusal.** A sign-in that fails writes and clears no marker, whatever was presented. The one `Set-Cookie` a refused request can carry is the renewal of a session it also presented, which sends back the markers it was given, unchanged, whatever email was typed.

**What a marker changes at sign-in.** The sign-in hashes the markers presented and looks for a device among them whose member has the email that was typed. Everything else (no cookie, an unknown or forgotten marker, a marker of another member, an email with no account) finds nothing and is the ordinary path, statement for statement: a marker cannot be used to ask whether an email has an account, because the only marker that changes anything is the one that already belongs to that email's member.

```mermaid
flowchart TD
    T[Sign-in: email, password, markers presented] --> D{A current device among the markers<br/>whose member has this email?}
    D -- no --> O[Ordinary path: every wait of the sign-in limits,<br/>counted per email, address, pair and network]
    D -- yes --> P{The device itself waiting?}
    P -- yes --> W[Wait answer]
    P -- no --> H[Password checked, outside the admission caps]
    H -- wrong --> C[Counted on the device only] --> X[401 invalid_credentials]
    H -- right, two-step sign-in off --> S[Device count cleared, marker replaced,<br/>new session for this device]
    H -- right, two-step sign-in on --> C2[Try given back, a code is needed:<br/>see Two-step sign-in]
```

- **The remembered path touches none of the counts of [[#Sign-in limits]]**, whatever the outcome. The pauses for the email, the pair, the address and the /48 do not apply to it, a wrong try from it adds to none of them, and a right password from it clears none of them.
- **Its tries are counted on the device row**, with the ladder of the email-and-address pair (5 wrong tries, then pauses of 1, 2, 4, 8 and 15 minutes; a right password or an hour without a wrong try starts again; with two-step sign-in on, a right code in place of a right password: [[#Two-step sign-in]]). The count lives on the row, so a restart of the server keeps it. A try is counted before the password is hashed and under the row's lock, so tries sent together cannot exceed the ladder. A try that arrives while the same device already has one being checked gets the wait answer with a one-second wait and is not counted. If the try being checked has started a pause, the second one is told that wait instead.
- **Password hashing.** A try from a remembered device is not subject to `passwords.max-per-address` or `passwords.max-waiting` ([[#Passwords]]): someone on the member's own address, or a crowd filling the waiting room, cannot have it refused. It still waits its turn for one of the `passwords.max-concurrent` hashes, and one device has at most one try in flight.
- **The bound on guesses.** The guesses against one member's email are `sign-in.email-limit` per window from devices that are not remembered, counted exactly as before, plus the ladder of each of that member's devices, of which there are at most 10. Nothing a stranger does without a marker changes the second term, and a marker is only ever issued after the right password or a link sent to the member's address.

**Storage.** A row of `devices` holds the member, the marker's hash (`marker_hash`), the browser and system families, when it was created and last used, the device's own try count and pause, and the marks of a removal (`removed_at`, `removed_by`). Queries leave out removed devices; removing a member deletes all of theirs.

- **Never listed across members.** The list and the removal name the acting member; another member's device id gets the same 404 as an unknown one.
- **The label is two closed lists**, a browser family and a system family, worked out by the server from the `User-Agent` at each sign-in. The phone app sends `Homeganizr/<version>` with `iPhone`, `iPad` or `Android`, and its browser family is `app`; the word is a label and gives no rights. The header itself is not stored, no network address is stored, and the app writes the words ("Firefox on Mac") in the member's language.
- **A session belongs to a device** (`sessions.device_id`). A device has at most one session: signing in again on it replaces the earlier one. Signing out deletes the session and leaves the device.
- **Removing** is Go code (`service/devices.go`), in one transaction that marks the row, erases the marker's hash and deletes the session.
- **At most 10 current devices per member**, counted in the transaction that creates the session, under the member's row lock (`FOR NO KEY UPDATE`) and once the member's devices are locked too, so a removal under way is never counted. A session start that finds more deletes the ones used longest ago, with their sessions, until 10 remain, never the device signing in.
- **Lock order:** the member's row, then the member's devices, then their sessions. A session start that displaces several devices locks them in id order; a reset and a member's removal mark all of the member's devices in one statement, under the member's row lock. Every flow that ends several sessions or devices of a member first holds that member's row in a mode that makes such flows take turns: a session start, a device's removal and signing out everywhere else `FOR NO KEY UPDATE`, a password reset and a member's removal in their own transactions. Signing out, and dropping an expired session, delete one session and take no other lock. With the sweep, they all follow the order, as does the check that ends every transaction of a session ([[#Signing out everywhere else]]), which takes its one lock, on a session, last, so ending a device and its session from two sides cannot deadlock. The device sweep deletes a device's session with it, and can wait a moment on a session another transaction holds.
- **Last use** follows the session's `last_used_at` (written at most about once an hour) and each sign-in.

**What ends a device.**

| Cause | The row | Its session |
|---|---|---|
| The member removes it from the list | Kept, marked with when and by whom; the marker's hash is erased | Deleted; `session.ended` reaches its windows |
| The member signs out everywhere else ([[#Signing out everywhere else]]) | Every device of the member but the one that asked is marked, with when and by whom, and its hash erased, in one statement | All of the member's sessions are deleted, the asking device's included, which gets a new one in the same transaction; `session.ended` reaches every window of the old ones |
| A new password chosen from an emailed link | All the member's devices marked and their hashes erased, in the reset's transaction; the resetting browser gets a new device (after the code step, with two-step sign-in on) | All deleted, as before |
| The member is removed from the household or deletes their account | All deleted in the removal's transaction, those marked earlier included | All deleted, as before |
| 90 days without use | Deleted by the sweep, on the same timer as expired sessions | Long expired |
| An eleventh device | The one used longest ago is deleted | Deleted |

A removal by the member, signing out everywhere else and a reset follow the [[product#Principles|deletion rule]]: the row stays, marked. A member's removal deletes their devices, since a device's name can identify a person. Erasing the hash at the same moment means a kept row can never match a marker again. Expiry and the eleventh device are housekeeping, like expired sessions, and delete the row. A device that is marked or past its 90 days never matches at sign-in, whether or not the sweep has run.

**Operations.** None is an MCP tool. All need a signed-in member.

| Operation | Address | Notes |
|---|---|---|
| List my devices | `GET /api/v1/devices` | Id, browser and system family (`browser`, `system`), whether it is this device (`current`), whether it is signed in (`signed_in`), the time of last use (`last_used_at`). Nothing about tries or pauses is in the answer. |
| Remove a device | `DELETE /api/v1/devices/{deviceId}` | 204. 404 `device_not_found`, 409 `current_device` for the device making the request, 429. |
| Sign out everywhere else | `POST /api/v1/devices/sign-out-others` | 204, with a new session cookie and a new devices cookie. 401, 403 `cross_origin`, 429. See [[#Signing out everywhere else]]. |

A change that a member's own request makes to their devices publishes `devices.changed` to that member only ([[live-updates#Real-time events]]). Log lines carry ids only, never a marker or a `User-Agent`.

#### Signing out everywhere else

The member-facing rules are in [[product#Devices]] ("Signing out everywhere else"). Orchestrator's decisions, 2026-12-13, for the owner to confirm. The operation answers one promise: once it has answered, nothing issued before it acts as the member, the asking browser's own earlier cookies included.

In one transaction, in the [[#Remembered devices|lock order]] (the member's row, then the member's devices, then their sessions):

Step 2's device locks are taken before step 1's deletions, so the order above holds.

1. **Every session of the member is deleted, selected by member and not by device.**
2. **Every device of the member but the asking one is marked removed**, with when and by whom, and its marker's hash erased, as a removal from the list does. All of the member's devices are first locked in id order, the asking one included.
3. **The asking device gets a new session and a new marker**, as a sign-in from a remembered device does, except for one thing: the new session takes the **start** of the one it replaces, so the absolute end of [[#How long a session lasts, and how many]] does not move. The device's count of wrong password tries and its pause are left exactly as they were: a session replaced without a password proves nothing about the password ([[#The password, asked again]]).

The member's row is held as a sign-in holds it (`FOR NO KEY UPDATE`), and as a single device's removal now does too. A sign-in of the same member arriving at the same moment therefore waits: it either committed before, and its session is ended with the others, or starts after, and stays. If the asking session was itself ended in the meantime, nothing changes and the answer is 401.

```mermaid
sequenceDiagram
    participant A as This browser
    participant S as Server
    participant B as Every other window of the member
    A->>S: POST /api/v1/devices/sign-out-others (session cookie, same origin)
    Note over S: one transaction: all sessions deleted, other devices marked and their hashes erased, new session and marker for this device
    S-->>A: 204, new session cookie, new devices cookie
    S-->>B: session.ended, then the socket is closed
    Note over B: other devices: sign-in. Other windows of this browser: still signed in, they reconnect
    S-->>A: devices.changed
```

- **Sockets.** `session.ended` is published to every session that was deleted, the asking device's old one included, and their sockets are closed. It goes out after the commit and after the answer, with its new cookies, has been written to the asking browser (the `afterwrite` package holds work until then), so that browser has the best chance of holding the new cookie before its windows are told. The sessions are already gone from the commit on; the publish only tells open windows. A window on another device asks who it is signed in as, is answered `not_signed_in` and shows sign-in. A window of the asking browser gets the same message, finds the same member through the new cookie and reconnects ([[live-updates#Session checks]]).
- **A request already on its way with an old cookie** cannot finish after the commit. A request is authenticated when it arrives, which can be well before its work is done (a slow body, a wait on a lock). So every transaction opened for a session ends with a check of that session, as the last statement before the commit (in the transactor): if the session is gone or past either end, the transaction rolls back and the answer is 401 `not_signed_in`. A transaction that wrote or locked anything takes the session's row `FOR KEY SHARE`, which a deletion conflicts with: the request either committed before the sign-out, or changes and returns nothing. A transaction that only read makes a plain check, since a lock cannot be taken in a read-only transaction and its answer is sent after the commit anyway. This holds for every way a session ends (sign-out, a device removed, a new password, a member removed), not only this one. The check comes last so that it follows the lock order above, sessions after devices, and it is the only lock it takes. Calls made with an [[#Agent tokens|agent token]] have no session and are not checked this way. The operations that end or replace the asking session themselves (sign-out, this one), the session lookup's own bookkeeping and the step that records the outcome of a password try ([[#The password, asked again]]) leave the check out. It cannot deadlock: it takes its lock last and holds nothing a session-ending flow still needs, and those flows take turns per member. Should PostgreSQL ever report a deadlock anyway, the transaction is rolled back, nothing is written, and the answer is the ordinary 500, safe to retry.
- **Who may ask.** The member, for themselves only: the operation takes no member or device id, and reads both from the session. It is a `POST` that sets cookies, so it is refused from another origin with 403 `cross_origin` like sign-in and sign-out, and a `GET` on the address is answered 405.
- **How often.** It shares the per-member limit of device removal.
- **Not touched:** the password, [[#Agent tokens]], and the sign-in counts. The forgotten devices meet the ordinary [[#Sign-in limits]] at their next sign-in.

**What signing out everywhere else leaves.** Whoever holds a live session of a member can ask for this, as they can remove each device: it needs no password. They sign the member out and keep the one session, which still ends at the absolute end of the sign-in it was copied from. Like a copied marker, a copied session can also spend that device's tries at the password and so keep the device itself waiting at sign-in; the member's other ways in are unchanged. The member's way back is their password, or a link by email, whose new password ends every session and device ([[#Password reset]]). What such a session cannot do is make itself last: see [[#The password, asked again]].

#### The password, asked again

The member-facing rules are in [[product#Devices]] ("The password, asked again"). Orchestrator's decision after the security review, 2026-12-13, for the owner to confirm. A session ends; two operations create access that does not end with it, so both require the acting member's current password in the request body: creating an agent token (`createAgentToken`, [[#Agent tokens]]) and inviting a member (`createInvite`, [[#Members and invites]]). Approving a connection of an assistant is a third way in, and it asks for more: a full sign-in on the server's page ([[#Connections of assistants]]). Sending an invite again does not.

- **One check for both**, `AccountService.ConfirmPassword`, made before anything is created or sent.
- **Wrong tries are counted on the session's device row**, by the code of the remembered sign-in path and on the same columns: one ladder for the device, whether a try was made at sign-in or here. A try is counted before the password is hashed and under the row's lock.
- **Only a right password clears the count and the pause**, at sign-in or here, besides the ladder's own hour without a wrong try. With [[#Two-step sign-in]] on, a right password clears nothing: only a right code does. Nothing a session cookie can do alone touches them: signing out everywhere else keeps them through the new session, a device cannot remove itself, and a session cannot get a second device or shed its own without the password. So whoever holds a copied session has that one device's ladder against the password (about a dozen tries in the first hour, then four an hour; about seven an hour at most by pausing for an hour between rounds, which is the ladder's own reset) and no other way to start it again. The larger bound on guesses against a member's password stays the one of the ordinary sign-in, per email ([[#Sign-in limits]]).
- **No way round the count.** The check refuses to run at all if it has nowhere to count.
- **Hashing** uses the shared queue with the admission of a remembered device ([[#Passwords]]); one device has one try in flight, so a second request sent at the same moment is asked to wait a second.
- **Answers.** 422 `wrong_password` on the field `/password`; 429 `too_many_attempts` with `Retry-After` while the device waits; 400 `invalid_request` for a missing, empty or over-long value (1 to 256 characters). None of them is 401: a wrong password never signs the member out.
- **Not reachable by an agent.** Both operations are reserved for the app, and a token is honoured on the agent endpoint only.
- **With the final check above**, a request made with a session that has since ended creates nothing even with the right password.

**What remains, stated plainly.**

- **A stolen marker.** Reading the cookie takes access to the device or its browser profile, where the session cookie usually sits beside it. With the marker alone, a thief gets the device's ladder of tries against that member (about a dozen in the first hour, then four an hour), can keep the device itself waiting, and can confirm a guess at which email the marker belongs to, since the remembered path answers differently from the ordinary one when that email is paused. They get no session and no way round the password. The next sign-in of the real device replaces the marker, and a password reset or removing the device ends it.
- **A browser that keeps no cookie** is never remembered and has the ordinary limits.

### Passwords

Passwords use Argon2id, with its parameters stored alongside the hash. The shared queue covers the first-run setup, sign-in, invite acceptance and [[#Password reset|choosing a new password]]. At most `passwords.max-concurrent` (default 4) hashes run at once. Sign-in with an unknown email costs the same time as a wrong password and is counted the same way. Waiting for a turn to hash is bounded: admission allows the active limit plus `passwords.max-waiting` (64) slots, with `passwords.max-per-address` (3) waiting or in flight per network address. A request over either limit receives 429 immediately. A sign-in refused by the hashing queue is given back on the email-and-address pair and the per-email count. Its address and IPv6 /48 counts remain. (When many refused tries for one email arrive at the same instant, a pause can still start before they are given back.) The Warn names which cap refused and is written at most once a minute per cap, with a count. A sign-in that still waits too long is answered with the standard timeout and logged at Warn.

**A try that was never compared is given back.** A sign-in that waits too long for its turn was never compared with the password, so its try is given back like a try the queue refused: on the email-and-address pair and the per-email count, while its address and IPv6 /48 counts remain. The same holds for any other error from the password check (a client that left during the wait, a stored hash that cannot be read). The check returns an error only before the hash is computed, never after a comparison. So a try is either compared with the password and counted, or not compared and given back, and no error gives a free guess.

- **What a flood can and cannot do.** Someone who causes such waits with many sign-ins keeps every one of them counted on their own address and network, which pause. On the member's email the tries are counted while they wait, so a pause can still start during the flood and stay after the tries are given back, as for refused tries above; the same number of real wrong guesses does the same at the same cost. A [[product#Devices|remembered device]] does not meet the pause of the email. Its own try still waits for a hashing slot like any other, and is given back on its device row when that wait ends without a comparison.
- **No account, same statements.** An email with no account is treated by the same statements, so the answer, the counts and the log do not tell the two apart.
- **On the device row.** On a remembered device, and when [[#The password, asked again|the password is asked again]], the try counted on the device row is given back in the same case.
- **A give-back takes back only its own try.** It lowers a count by one only while the counter still holds the count the try was added to. A count that started again since (the window ended, a right password cleared it, or the count was forgotten and made again) holds only other tries and is left as it is. A count never goes below zero, and a pause that other tries earned stays. So tries that race for one email cannot bring a count below what the others counted, and the count of compared guesses stays exact.
- **Bounded, whoever is still there.** Every give-back runs for at most 5 seconds whether or not the client is still connected. A give-back of a count in memory cannot fail; one in Valkey fails when Valkey goes away, and the try then stays counted until its count ends ([[#Where the counts live]]). If the give-back on a device row fails, the try stays counted; after an error from the password check a Warn is logged ("password try not given back") and the answer is the one of the check.

### The stored form of an email

One function, `StoredEmail` in `backend/internal/service/email.go`, turns the text of a request into the form that is stored and compared, or answers that the text is not an email. Every path that takes an email from a request uses only its output: the first-run setup, sign-in and its remembered-device lookup, invites, password reset, and every counter key. What a member sees of this is in [[product#One address, however it is encoded]]. Orchestrator's decisions, 2026-12-13, taken for the owner.

```mermaid
flowchart LR
    Typed[Text of the request] --> Refuse{Invisible character?}
    Refuse -- yes --> Invalid[invalid_email]
    Refuse -- no --> Fold[Width forms, lower-case and NFC, until stable]
    Fold --> Domain{Domain non-ASCII or xn--?}
    Domain -- yes --> Idna[IDNA lookup rules, Unicode spelling]
    Domain -- no --> Check[Shape, length, valid address]
    Idna --> Check
    Check -- fails --> Invalid
    Check -- passes --> Stored[Stored form]
```

- **The fold.** The text is trimmed. Then full-width and half-width forms become their ordinary forms (the width mapping of PRECIS, RFC 8264), the part before the `@` is lower-cased, and the text is put in Unicode's composed form (NFC), repeated until it no longer changes, so the function gives the same result when applied to its own output. NFC joins composed and decomposed accents, and it is the form mail providers are told to use (RFC 6530).
- **Mail goes where it went.** The rule behind every choice here: mail goes to the mailbox it went to before, except for a width form, for two texts that NFC says are the same text, and for two domains that the IDNA rules say are the same domain. Anything stronger can send one person's reset link to another person, so nothing stronger is applied (decided after the security reviews):
  - *No compatibility folding (NFKC).* It would join thousands of letters that NFC keeps apart, such as a ligature `ﬁ` with `fi`, the long `ſ` with `s`, or two spellings of a Thai vowel. A provider that follows NFC can give those to two people. They are neither folded nor refused: they stay the different addresses they always were.
  - *No case rule beyond lower-casing.* The Greek final sigma `ς` and `σ`, the dotless `ı` and `i`, and `ß` and `ss` stay different, in the local part and in the domain; `αλς.example` and `αλσ.example` are two domains. The cost is that an address with a final sigma typed in capitals is another address than the one typed in small letters.
  - The one known exception is a capital dotted `İ` typed in a domain, which now follows the IDNA rules.
- **The domain.** A domain that is plain ASCII after the width mapping, with no `xn--` label, is lower-cased and keeps the rules it always had. Any other domain goes through the IDNA lookup rules, applied to the domain as it was typed and with nothing after them, and is stored in its Unicode spelling, so `bücher.de` and `xn--bcher-kva.de` are one domain. A domain those rules refuse, such as an `xn--` label that does not decode, is not an email. Mail is sent to the ASCII spelling of the domain, so a relay does not need SMTPUTF8 for it.
- **Validation is on the stored form.** The fold can turn a full-width `＠` or `．` into the real one and can make the text longer, so the shape, the length limit and the address check run after it.
- **Refused, never removed.** Control and format characters, default-ignorable code points (zero-width characters, the soft hyphen, variation selectors), the Hangul fillers and code points that Go's Unicode tables do not assign are refused before and after the fold. A refused email is answered with `invalid_email`. At sign-in that is a 422 for any text with no stored form, counted on the network address, since there is no address to count on.
- **Not folded.** Dots, plus tags, look-alike letters of different alphabets and the letters named above stay different addresses, for the reason in the product specification. For [[#Members and invites|the mailbox counters]] only, the plus tag is cut and letters that differ only by Unicode simple case folding count as one, so `ΝΙΚΟΣ@…`, `νικος@…` and `νικοσ@…` share the limits on mail of one mailbox.
- **Go is the authority.** The database does not compute the form. Live credentials and waiting invites carry checks that the email is NFC-normalised and has no `xn--` domain label, next to the older lower-case check. The checks cover every row, withdrawn invites too; only the unique index of invites leaves those out. There are no retired credentials: a removal deletes the row. The checks catch a path that forgot the function. They need the UTF-8 database that [[deployment]] asks for.
- **Nothing depends on membership.** The function reads only its input and runs before any database work. The statements that follow are the same for an address with an account and one without.

### Sign-in limits

Every count of this section is kept in Valkey when the server has its address (`valkey-url`, `HOMEGANIZR_VALKEY_URL`; owner's decision, 2026-12-27). There is no counter table. A restart of the server then keeps every count and every pause in progress. Without the address the counts are kept in the memory of the process, and **a restart forgets them all**. [[#Where the counts live]] gives the details. Two counts are in PostgreSQL and survive either way: the tries of a [[#Remembered devices|remembered device]], which live on its row, and the number of agent tokens a member created. [[product#Joining and signing in|The product specification]] gives the behaviour ("Too many wrong tries").

**Wrong sign-in tries.**

| Counted on | Limit |
|---|---|
| Email and network address together | 5 wrong tries in a row |
| Network address (an IPv6 address counts as its /64) | 20 |
| Email, from anywhere | `sign-in.email-limit` (50) per `sign-in.email-window` (1h, at most 1h) |
| A whole IPv6 /48 | `sign-in.network-limit` (200) an hour |

- **The pause** is 1 minute, doubling with each further wrong try up to 15. A count is forgotten after an hour without a wrong try. A right password clears the pair, and takes its own try back from the other counts. With two-step sign-in on, a right password only takes its own try back; the right code clears the pair ([[#Two-step sign-in]]).
- **Tries per email are counted in 65,536 fixed places.** The place of an email is a keyed hash of its [[#The stored form of an email|stored form]], with a key made at each start. A place is never thrown away to make room, so a flood of invented emails cannot make the server forget the count of a member's email, and the count is the same whether the email has an account or not. Two emails can fall in the same place and then share its count.
- **The other counts** (address, pair, network) are in a map of 100,000 entries. When it is full, the entries that count nothing go first, then the least recently touched. A full map never refuses a request.
- **The setup code** ([[#First run]]) is counted on the same address and /48 keys: 20 wrong tries per address and 200 per /48 an hour, with the same pauses. A right code gives its try back.
- **The client's address** is the connection's address unless `http.trusted-proxies` lists proxies whose forwarded header may be believed (default: none).

**Links and tokens.** Each service has maps of its own, of 100,000 entries each.

| What | Limit |
|---|---|
| Joining with an invite link, or choosing a password with a reset link | 10 tries an hour per live link, 20 per address, 200 per /48 |
| Asking for a reset link | `password-resets.request-limit` (5) an hour per address, `password-resets.request-network-limit` (50) per /48 |
| Reset mail to one recipient | 1 a minute and `password-resets.recipient-limit` (5) an hour; past that the message is not sent and the answer does not change |
| Failed uses of an agent token | `agent-tokens.failure-limit` (20) an hour per address, `agent-tokens.failure-network-limit` (200) per /48 |
| Invite mail | See [[#Members and invites]] |

**Per member.** The limits on writes, previews, searches and uploads are token buckets per member, always in the memory of the process, never in Valkey: they refill in about a minute, so a restart gives away one burst at most; an idle one is dropped after 10 minutes. Each is described with its feature ([[places#Limits]], [[scheduling]]).

**What remains, stated plainly.**

- **Without Valkey, a restart gives everyone their tries back.** Someone who can make the server restart can guess again at once. Nobody outside can restart it, and a remembered device's count survives.
- **While Valkey is away, memory has its own counts.** A pause held in Valkey does not apply until Valkey is back, and the tries made meanwhile are counted from zero. Someone who can stop Valkey gets the tries of a fresh start, not unlimited tries. A try counted just before Valkey goes cannot be given back, and stays until its count ends.
- **Two emails in one place share a count**, so a member can meet a pause that another email earned. With at most five members and 65,536 places this is rare, and a remembered device does not meet it.
- **An address's own count can be forgotten early** when the map of 100,000 entries turns over. That takes about as many distinct addresses within the hour. The count per email, which bounds the guesses against a member, is not in that map.

### Two-step sign-in

The member-facing rules are in [[product#Two-step sign-in]]. Migration `00007_two_step.sql` adds three tables; no setting is added, every number below is a constant.

**Storage.**

| Table | Holds |
|---|---|
| `two_step` | One row per member with a set-up or with two-step sign-in on: the secret (20 random bytes), `expires_at` for an unconfirmed set-up or `confirmed_at` once on (exactly one is set), `last_step` (the last accepted time step), `wrong_codes` and `codes_wait_until`. |
| `recovery_codes` | The SHA-256 of each recovery code, deleted when used. Removed with the `two_step` row. |
| `second_steps` | A sign-in that waits for its code: the hashes of the two halves of the proof, the member, the remembered device if the password came from one, the failures, and the expiry. Removed with the `two_step` row. |

- **The secret is stored as it is.** The server must read it to check a code, and it has no secret of its own to protect it with. A database dump therefore holds these secrets, and whoever has one can make the codes ([[deployment#Start, upgrade, back up, restore]]). The secret is in one API answer (`startMyTwoStep`) and recovery codes are in two (`confirmMyTwoStep`, `replaceMyRecoveryCodes`); nothing gives them again, and no event, log line or agent tool carries them.
- **Codes** follow RFC 6238: 6 digits, 30 seconds, HMAC-SHA-1, one step of tolerance each way. Only a time step later than `last_step` is accepted, under the row's lock, so a code never works twice, also when two requests race. The code that confirms a set-up cannot sign in afterwards. Spaces and hyphens are ignored.
- **Recovery codes** are 80 random bits each, shown as `XXXX-XXXX-XXXX-XXXX`; case, spaces and hyphens do not count.

**The two steps.**

```mermaid
sequenceDiagram
    participant Person
    participant API
    Person->>API: POST /api/v1/session (email, password)
    API-->>Person: 202 second_step_needed, proof in the body, second-step cookie
    Note over API: no session, no device yet
    Person->>API: POST /api/v1/session/second-step (proof, code)
    API-->>Person: 200 Me, session cookie, device remembered
```

- **The password step** answers 202 `second_step_needed` instead of creating a session. A wrong password answers exactly as before, so nothing tells a stranger that two-step sign-in is on.
- **The proof** has two random halves: one in the answer's body, one in the cookie `__Host-homeganizr_second_step` (HttpOnly, SameSite=Strict, Path=/, 5 minutes). Only their hashes are stored. It is bound to that cookie, to the member and to the remembered device the password came from, works once and for the code step only. The app on a phone keeps the cookie in memory only.
- **The code step**, `completeSignIn`, is the only path that signs these members in: the only one that starts a session or remembers a device for someone who has no session. [[#Signing out everywhere else]] and a password change replace the session of a signed-in member without a code, and keep its start. 410 `second_step_over` for a proof that is unknown, used, expired or spent; 422 `wrong_code`; 429 `too_many_codes` or `too_many_attempts`.
- **A password reset** for such a member changes the password, ends every session and forgets every device, then answers 202 the same way. It never removes the `two_step` row.
- **A password change or reset ends** the member's unfinished set-ups and waiting sign-ins. So do removing the member and deleting the account. The sweep removes expired ones.

**Limits.**

- **5 wrong codes end a proof**; the fifth answers 410. Wrong recovery codes count here.
- **Wrong app codes are counted on the member's row**: from the 10th, the app's codes wait 15 minutes, then 30 minutes, 1, 2, 4, 8, 16 and 24 hours. Neither time nor a new password clears the count; a right app code does, and so does turning two-step sign-in off. A recovery code neither waits on this count nor clears it. During a wait the code is not looked at. This closes slow guessing by someone who has the password (from the security review).
- **Sign-in limits at the code step.** On a device that is not remembered, a wrong code counts on the email, the pair, the address and the network, but pauses on these do not hold a code back: otherwise a stranger who knows only the email could make the right code be refused (from the security review). On a remembered device, the wrong code counts on the device and the device's pause holds the code back. An unknown proof counts as a wrong try for the network address.
- **A right password clears no count** for these members; its own try is only given back. A right code clears the device's count, or the pair's.
- **The forms on Me** (turn off, new recovery codes) count the password and the code as one try on the device.
- **The owner's reset**, `turnOffMemberTwoStep`, asks for the owner's password, at most 10 an hour for the household: 409 `own_two_step` on the owner's own row, 409 `two_step_off`. It removes the row, the recovery codes and the waiting sign-ins, and keeps the member's sessions, devices and password.
- **The server command** `homeganizr two-step-off EMAIL` does the same from the server, as the application role, without the app running ([[deployment#Start, upgrade, back up, restore]]). Open screens get no event from it.
- **Every operation here is `x-mcp: false`.** The member list carries `two_step_sign_in` only when true and never for an agent.

### Where the counts live

The counts of [[#Sign-in limits]], of the invite and reset mail, of the link tries and of the failed agent tokens share one store (`backend/internal/store/valkey/`).

- **Keys.** Every key starts with `homeganizr:limits:` and ends by itself when its window or pause does. No key holds an email, a network address or a token: what is counted is named by a keyed hash (HMAC-SHA-256). The key of that hash is a random secret that the server makes once and keeps in Valkey under `homeganizr:limits:secret`; it is the only key that does not end. The places of the count per email are found with the same secret, so they stay the same across restarts.
- **Counting is atomic.** A try is counted and checked in one step in Valkey, so tries that arrive together cannot both pass a limit.
- **The cap.** Each group of counts holds at most 100,000 entries, as in memory. The places of the count per email are outside that cap, so a flood cannot push them out.
- **When Valkey is away.** A call to Valkey waits at most 250 ms. After a failure the server counts in memory, as it does without the address, and one request tries Valkey again every 5 seconds. It never lets a try through uncounted and never refuses everybody. The log has one warning when Valkey goes and one line when it is back. An address the server cannot use gives a warning at the start and does not stop it.
- **One install, one Valkey database.** Two installs that shared one would share their counts and their secret.

### Identity carriers

The app carries its session in a cookie, in a browser and on a phone or a tablet alike ([[#Sessions on a phone or a tablet]]). The [[mcp#Member access|MCP carrier]] is a token in a header, read at `/mcp` only: a personal access token ([[#Agent tokens]]) or the access token of a connection ([[#Connections of assistants]]). One step, the authenticator, turns a request into "this member" and places it in the context; each carrier (the session cookie, the agent token's header) is a small reader in front of it. Nothing below that step knows or asks how the member was identified. A session is a record of a signed-in device, not a cookie: nothing about it depends on the browser. Protections that exist only because of cookies, such as those against cross-site requests, belong to the cookie reader and are not required of other carriers.

### Agent tokens

A personal access token ([[product#Agent access]]) is a random value of at least 32 bytes behind the prefix `hgz_`, which lets secret scanners recognise one. Only its SHA-256 is stored, unique; the token is looked up by that hash and returned once, by the operation that creates it.

- **Table `agent_tokens`.** A token is found by the hash that the request presents. Queries leave out the tokens of removed members.
- **Revocation keeps the row.** Revoking sets `revoked_at` and `revoked_by`, and an expired row stays. A database trigger makes revocation final. Creating and revoking hold the acting member's row first, before the token's row. Creating uses `FOR NO KEY UPDATE` so two creations by one member take turns. Revoking uses `FOR KEY SHARE` on the member and `FOR UPDATE` on the token. `last_used_at` is written at most about once an hour. [[#Members and invites|Removing a member]] deletes all their tokens in the same transaction, the revoked and expired ones included: a token's name can identify a person.
- **What a token may do** is stored on it: read or read and write, and the explicit list of tool names it was given, so it never gains a tool added later. A member has at most 10 active tokens; the count is checked in the same transaction as the insert. Because rows are kept, a member may create at most 50 tokens in any 30 days, revoked ones included (`agent-tokens.creation-limit`); one more is refused with 409 `too_many_new_tokens`. The list returns at most 100 tokens: active ones first, newest first, then those that ended in the last 30 days, the most recently ended first. A life is 30, 90 or 365 days, computed by the server.
- **The household's limits** are three columns of `household`: agent access on or off (on by default), the list of tools switched off (empty by default, so a new tool arrives allowed) and `agent_settings_version`, which grows with every real change. Only the owner changes them. A change names the tools to switch off or on and is applied to the stored list in one statement, so two windows changing different tools do not undo each other; the version lets a window ignore an answer older than what it shows.
- **Failed uses** are counted with the sign-in limits ([[#Where the counts live]]), per address (an IPv6 address counts as its /64; `agent-tokens.failure-limit`, default 20 an hour) and per IPv6 /48 (`agent-tokens.failure-network-limit`, default 200). A valid token is always accepted, whatever its address has done: only a failed use is counted, and past either limit a failed use gets 429 with the wait in place of 401, until the hour ends. A failed use is counted on the address and on the /48 together, or on neither: once one of them is at its limit, further failures there add to no count. Changes to tokens and limits are limited per member (`agent-tokens.write-rate-per-minute`, default 10, `agent-tokens.write-burst`, default 5).

### Connections of assistants

A connection is what a member approved for an assistant ([[product#Connecting an assistant]]; the protocol is in [[mcp#Connecting with OAuth]]). The migration `00009_oauth.sql` adds two tables.

| Table | Holds | Stored as |
|---|---|---|
| `oauth_connections` | One row per connection: the member, the client's id, name and site, read or read and write, the list of tool names, when it was made, last used and ends, `revoked_at` | The access token, the refresh token (its family and its full value) and the refresh token used last, each as SHA-256 only |
| `oauth_approvals` | One row per approval page in progress: the member, the client, where the answer goes, the `state`, the PKCE challenge, what was asked and given, then the code and the connection it made | The page's value, the cookie and the code, each as SHA-256 only |

- **No secret is stored in a readable form.** A dump holds only hashes of them.
- **Rights.** The application role may read, insert, update and delete in both tables. Triggers `oauth_connections_live_member` and `oauth_approvals_live_member` refuse a row for a removed member; `oauth_connections_end_is_final` makes an ended connection stay ended.
- **The page shares the sign-in checks and opens no session.** Email, password and the code of [[#Two-step sign-in]] go through the same code as a sign-in, with the same counts and waits ([[#Sign-in limits]]), but the result is an approval row: no session, no remembered device.
- **Ending.** The member's "End access", the assistant's revocation, and a code or an old refresh token used again set `revoked_at`; the row stays, like a revoked token. A connection also stops after 90 days without a renewal (the life of its refresh token, renewed each time) and 365 days after it was made. Connection rows are not swept.
- **With a member.** [[#Members and invites|Removing a member]], or a member deleting their account, deletes their connections and approvals in the same transaction.
- **A new password**, from the Me screen or from an emailed link, keeps the connections, as it keeps tokens, and deletes the approvals that were not yet exchanged.
- **Limits.** 10 live connections per member. New connections in 30 days: the value of `HOMEGANIZR_AGENT_TOKENS_CREATION_LIMIT` (default 50), counted apart from tokens. Ending one counts among the member's agent changes. `/oauth/register` stores nothing and has no limit of its own.
- **Housekeeping.** The sweep of expired sessions also deletes approvals that ran out more than a minute ago.
- **Live.** `agent_tokens.changed` goes to the member when a connection is made or ended ([[live-updates]]).

## Demo servers

What a demo is for a visitor is in [[product#Demo servers]]; its settings are in [[deployment#Demo servers]].

- **The marker.** The migration `00006_demo.sql` adds `household.demo_seeded_at`. It is given when the household is created and never after: a trigger refuses any later change. So the household of a normal server can never become one that a reset erases. It is NULL on every normal server.
- **Start-up checks it both ways.** A demo server refuses a database whose household has no marker, and a normal server refuses one whose household has it.
- **The erase function.** `demo_erase_household()` runs with the rights of the tables' owner, since the application role may delete neither the household nor its members. It locks every table of the household, checks for itself that the household is a demo's and refuses any other. A request that was reading ends as one that is not signed in any more. It waits a short time for each lock and gives up after about four seconds, so a change in progress is never ended as one side of a deadlock. A new table must be added to the function by a new migration; a test fails until it is.
- **The seed and the reset.** The demo service fills the empty database and runs the reset at the interval and at each start. The files of pictures are left to the job that erases them.
- **Shared accounts.** Visitors sign in as the same two members. On a `public` demo a member may therefore have 500 devices, and the list a visitor reads shows only their own.
- **Two-step sign-in on a demo.** A `public` demo refuses turning it on or off, new recovery codes and the owner's reset; a reset of the demo erases the three tables of [[#Two-step sign-in]]. It refuses new connections of assistants and new tokens for them, and a reset erases the two tables of [[#Connections of assistants]].
- **Limits per client address on a `public` demo**, beside the usual ones: 20 sign-ins an hour on new devices (40 for an IPv6 /48), 20 live connections, and the limits on changes counted for each member and address together instead of for each member alone. For live connections and for changes, the addresses of one IPv6 /48 block count as one address.

## First run

The member-facing rules are in [[product#Joining and signing in]]. A new server has no household and no account. The first person to open the app sets the household up and becomes its owner. They prove that they run the server with a **setup code** (owner's decision, 2026-12-24).

```mermaid
sequenceDiagram
    actor Person
    participant App
    participant API as Backend
    participant Log as Server log
    API->>Log: at each start without a household: the setup code
    Person->>App: open any address
    App->>API: GET /api/v1/setup
    API-->>App: 204, the server waits for its setup
    App-->>Person: the setup screen
    Person->>Log: read the code
    Person->>App: code, name, email, password, time zone, language
    App->>API: POST /api/v1/setup
    alt code wrong
        API-->>App: 422 wrong_setup_code
    else code right
        API->>API: one transaction: household, owner, Home, credential, session, device
        API-->>App: 201, signed in
    end
    Note over App,API: From then on both requests answer 404
```

- **The code.**
  - *Made by the server.* When `setup.code` (`HOMEGANIZR_SETUP_CODE`) is empty, the server makes a code at each start for as long as there is no household: 25 characters of base32 in five groups of five. It lasts until the process ends. `serve` writes it in its log before it listens, at Warn, in the attribute `setup_code`. When it is typed, case, spaces and hyphens are ignored.
  - *Chosen by the operator.* A code in `setup.code` has 12 to 256 characters, is never written in the log, and must be typed exactly.
  - Both are compared in constant time. Wrong tries are limited ([[#Sign-in limits]]).
- **The operations.** Both are public, same-origin only, ignore any session, and are not MCP tools.

  | Operation | Address | Notes |
  |---|---|---|
  | Does the server wait for its setup? | `GET /api/v1/setup` | 204 while there is no household. 404 `not_found` once there is one. |
  | Set the household up | `POST /api/v1/setup` | Code, name, email, password, time zone, language. 201 with the `Me` resource and the session cookie. 404 `not_found` when a household exists, 422 `wrong_setup_code` on the field `/code`, 429 `too_many_attempts` with `Retry-After`, 400 or 422 for a bad name, email, password or time zone, 403 `cross_origin`. |

- **Order of the checks:** a household exists already, the code, the name, the email, the password, the time zone, then the password hashing queue.
- **One transaction** creates the `household` row, the owner (the first colour), the Home place, named in the owner's language, the credential, the session and the device. Of two setups sent at the same moment one wins and the other gets 404.
- **After the setup** the code stops working and the screen never comes back. A request to the setup address gets the same 404 as an unknown address. There is no other way to create a household, and no second household.
- **The owner's email is not confirmed.** No message is sent at setup, and the owner is signed in at once. An owner who mistyped their address cannot receive a password reset link, and whoever holds the mistyped mailbox could ask for one. Accepted (2026-12-24): the person at the setup screen runs the server.
- **Names.** The setup and [[#Members and invites|member invitations]] share name validation. A name must have at least one visible character after trimming. Combining marks and private-use characters can accompany a visible character. A name with no visible character receives the localized `422 invalid_name` response.
- **In development** the code is fixed in `mise.toml`, and `mise run app:member` does the setup ([[development]]).

## Password reset

The member-facing rules are in [[product#Forgotten password]]. A reset follows the pattern of [[#Members and invites|invites]]: a random token sent by email, only its hash stored, carried in the URL fragment of a public screen (`/reset-password`), exchanged together with a password for a session. It shares their counters, password queue and session code, and has a mail queue of its own. Neither operation is an MCP tool.

| Operation | Address | Who | Notes |
|---|---|---|---|
| Ask for a link | `POST /api/v1/password-reset-requests` | Public | Email. 202 with no body, whatever the address. 400 `invalid_request`, 403 `cross_origin`, 422 `invalid_email` (shape only), 429, 503 `unavailable`. The session is neither read nor changed. |
| Choose a new password | `POST /api/v1/password-resets` | Public | Token and password; 201 with the `Me` resource and the session cookie, or 202 `second_step_needed` with the second-step cookie and no session for a member with two-step sign-in on ([[#Two-step sign-in]]). 400 `invalid_request`, 403 `cross_origin`, 409 `password_reset_already_signed_in` (session and link both left as they are), 410 `password_reset_link_unusable`, 422 `password_too_short`, 429, 503 `unavailable`. |

- **The request learns nothing about the address.** It checks the shape of the email, charges the limits, reserves a place in the mail queue for reset mail (16 places, 503 when full) and answers 202. It does the same work and counts the same way for a member's address and for any other. Only the mail worker looks the address up, after the answer has gone. For an address without a current member (unknown, a removed member, or only a waiting invite) the worker sends nothing, stores nothing and logs nothing.
- **Storage.** `password_resets` holds the token's SHA-256 as its key, the member, when it was created and when it stops working (`password-resets.lifetime`, default 1h, between 5m and 24h). A link is created in a transaction that holds the member's row and requires a current member with a live credential. The rows follow the member: removing a member deletes their links in the same transaction, and a link cannot be created for a member whose removal has committed. One window remains: a removal that commits after the link is stored and before the mail leaves still lets that one message go out; its link is already deleted and answers 410.
- **A newer link replaces the earlier ones only once the mail is accepted.** The worker stores the new link, sends the message, and after the mail server accepts it deletes that member's links created before this one. A newer link is never retired by an older message, even when the older message is accepted last. If the send fails or is cut short by a shutdown, the worker deletes the new link and leaves the earlier ones alone. Several links for one member can therefore be live for a moment; each works once.
- **Choosing the password** runs in one transaction (`service/password_reset.go`): it holds the member's row (`FOR NO KEY UPDATE`, first in the lock order, so a removal under way wins and the answer is 410, and so it takes turns with the retiring of earlier links), claims the link by its hash and checks its expiry on the server's clock, writes the new Argon2id verifier, deletes all the member's links and all their sessions, expired ones included, ends their unfinished set-ups and waiting sign-ins, and creates the new session, or for a member with [[#Two-step sign-in]] on stores a sign-in that waits for a code. It waits for a session that another transaction holds. It cannot deadlock with the session sweep, which passes over held sessions; the wait is bounded by the statement timeout, after which the answer is 500 and the link still works. Any failure rolls the claim back, so a link is never spent by a reset that did not happen: a database failure answers 500 and the same link works again.
- **A sign-in under way cannot outlive a reset.** After checking the password, sign-in holds the member's row and then the credential (`FOR SHARE`) and is refused with the ordinary 401 `invalid_credentials` if the verifier is no longer the one it checked. Writing the new password waits for such a sign-in, and the reset then deletes its session. A try refused this way, or because the member was removed meanwhile, stays counted as a wrong try. Any other failure after the password check (the database, a client that left) gives the try back. Once the session is committed, the sign-in succeeds. The database receives the hash of the token, never the token. After commit the member's other open windows receive `session.ended` ([[live-updates#Session checks]]). [[#Agent tokens]] are not touched.
- **One answer for a link that cannot be used.** Unknown, used, replaced, too old, or for a member since removed: always 410 `password_reset_link_unusable`.
- **Limits**, counted with the sign-in limits ([[#Where the counts live]]). Per recipient address: one message a minute and `password-resets.recipient-limit` (5) an hour; past that the message is suppressed and the answer is still 202. Per network address (an IPv6 address counts as its /64): `password-resets.request-limit` (5) requests an hour; per IPv6 /48: `password-resets.request-network-limit` (50); past either, 429 with `Retry-After`, whatever the email. Choosing a password is limited to 20 tries per address and 200 per /48 an hour, plus 10 tries an hour per token.
- **Sign-in counters are separate.** Neither operation counts as a sign-in try or clears a sign-in count ([[#Sign-in limits]]).
- **Clean-up and logs.** Expired links are swept in batches, on the same timer as the expired sessions. Log lines carry ids only, never an email or a token ([[observability#Logging]]).

```mermaid
sequenceDiagram
    actor Person
    participant API as Backend
    participant W as Mail worker
    participant Inbox
    Person->>API: ask for a link (email)
    API->>API: check the shape, charge the limits, reserve a queue place
    API-->>Person: 202, the same for every address
    API->>W: queue the request
    W->>W: look the address up
    opt a current member has that email
        W->>W: store the new link (hash only)
        W->>Inbox: mail with the link, in the member's language
        alt mail accepted
            W->>W: delete the member's earlier links
        else mail refused
            W->>W: delete the new link, earlier ones keep working
        end
    end
    Person->>API: token and a new password
    alt link usable
        API->>API: one transaction: claim the link, set the password, end all sessions and links
        alt two-step sign-in off
            API-->>Person: 201, new session, signed in on this device
        else two-step sign-in on
            API-->>Person: 202, a code is needed
        end
    else unknown, used, replaced, too old, member removed
        API-->>Person: 410
    end
```

## Changing the name, the password and the email

The member-facing rules are in [[product#Me]]. Every operation here is new; none replaces an earlier one, so an app of an earlier release keeps working.

| Operation | Address | Who | Notes |
|---|---|---|---|
| Change own name and colour | `PATCH /api/v1/me/profile` | The member | 422 `invalid_name`, 409 `colour_taken`. 20 a minute per member, burst of 10, in memory like the other per-member limits. |
| Change the password | `PUT /api/v1/me/password` | The member, with the current password | `wrong_password`, `password_too_short`. 10 an hour per member. |
| See, ask for, cancel an email change | `GET`, `POST`, `DELETE /api/v1/me/email-change` | The member; asking needs the password | 422 `email_unchanged`, `invalid_email`. |
| Confirm an email change | `POST /api/v1/email-confirmations` | Public, with `token` and `password` | 410 `email_change_link_unusable` for every reason the link cannot be used. |

- **The password change** gives this device a new session with a new absolute start (the start of the old session, for a member with two-step sign-in on), ends the member's other sessions, forgets their other devices, and ends their reset links and a waiting email change, as a reset does ([[#Password reset]]). Agent tokens stay. It is refused with 503 `unavailable` when the notice mail cannot be queued.
- **Wrong passwords** use the counts that exist: the device's count when signed in ([[#Remembered devices]]), and the sign-in counts on the confirmation page ([[#Sign-in limits]]). There is no second set.

### Changing the email

- **Storage.** `email_changes` holds at most one row for a member: the new address and the hash of the link's token, never the token. A new request replaces the row. The sweep deletes rows whose link is over (`swept_email_changes`).
- **The link** follows the pattern of [[#Password reset]]: a random token, sent by mail, carried after `#` to a public screen, valid for `password-resets.lifetime` (`HOMEGANIZR_PASSWORD_RESETS_LIFETIME`), used once.
- **The link alone changes nothing.** The confirmation also takes the account's password, counted as a sign-in try. Otherwise a mistyped address would hand the account to the owner of that mailbox.
- **Confirming** checks the address again in the same transaction, under the unique rules of [[#The stored form of an email]] and of invites. Then the email changes, the member's reset links end and their sessions stay. Every reason it cannot be used gives the same answer.
- **Nothing about membership leaks.** A request for an address that is a member's or has an invite, even an expired one, gets the same answer and writes the same single log line as any other; no mail goes to that address, and the row waits until it runs out.
- **Limits**, counted with the sign-in limits ([[#Where the counts live]]): requests, 5 an hour and 20 a day per member, 1 a minute per mailbox (tags after a plus sign count as one mailbox), 20 an hour and 30 a day for the household; tries at a link, 20 an hour per address, 200 an hour per IPv6 /48 and 10 an hour per link. Past one, 429 `too_many_requests` or `too_many_attempts`.
- **Mail**, through the queue of the reset mail ([[#Password reset]]), in the member's language: password changed; to the current address, a change was asked for, without the new address; to the new address, the confirmation link; to the old address, the email was changed. Only the confirmation holds a link.
- **Live.** `email_change.changed` tells the member's open windows that a change waits, was cancelled or was confirmed ([[live-updates#Real-time events]]).

## Members and invites

Member and invite reads, limits and uniqueness rules apply to current rows. See the [[product#Principles|deletion rule]].

Removed places, items, members and invites stay in their tables, marked, and every query leaves them out. Withdrawn invites stay only until the next removal of a member. A removed member's row is emptied, and a constraint (`members_name_check`) refuses a name on it. Triggers refuse a new reference to a removed member: on credentials, devices, sessions, password reset links, agent tokens, two-step sign-in, a task's assignee and an occurrence's actor. The audit fields can still name a former member. The task editor's [[scheduling#Completion history|completion history]] is read in one snapshot, and a completion by a removed member keeps its date and carries no member id.

The member-facing rules are in [[product#Members and invites]]. An invite is a random token sent by email, of which only the hash is stored, carried in the URL fragment of a public screen (`/join`), and exchanged together with a password for a member and a session.

**Storage.** A row of `invites` holds the token's hash (unique), the email (in [[#The stored form of an email|the stored form]]), the name, when it was created and last sent, and when it stops working. Three more columns hold a link that was sent again and that the mail server has not accepted yet: `next_token_hash`, `next_sent_at` and `next_expires_at`. One more column, `delivery_failed` (false by default), records that the latest "Send again" was not accepted by the mail server; see "Sending again" below. There is one waiting invite per email: the unique index on the email excludes withdrawn invites, so a new invite can coexist with the retained row. The public join request finds an invite only by the token hash it presents, as the current link or as the pending one. Invites whose time has passed are not swept: they stay, shown to the owner as run out, until sent again or withdrawn, and the ceiling below bounds them. The server's clock decides expiry, when the invite is looked up and again after the members lock.

**Operations.** None is an MCP tool (`x-mcp: false`; [[product#Members and invites]], "Agents"). `listMembers` stays one, and says which member is the owner. The owner check is one function, `requireOwner`, shared with the owner's time-zone change ([[scheduling#The owner changes the time zone]]).

| Operation | Address | Who | Notes |
|---|---|---|---|
| List waiting invites | `GET /api/v1/invites` | Owner | Id, name, email and the time the link stops working. Nothing about whether the email has an account. |
| Invite | `POST /api/v1/invites` | Owner | 201. Refusals: 409 `already_invited`, 409 `household_full`, 422 `invalid_name`, `invalid_email`, `wrong_password`, 429, 503 `unavailable`. |
| Send again | `POST /api/v1/invites/{inviteId}/resend` | Owner | 200 with the invite as stored: the earlier link and its end date. An eligible resend stores the new link as pending and hands the message to the queue; see "Sending again" below. A refused resend changes nothing. 404 `invite_not_found`, 429, 503. |
| Withdraw | `DELETE /api/v1/invites/{inviteId}` | Owner | 204. 404 `invite_not_found`. |
| Join | `POST /api/v1/invite-acceptances` | Public | Token and password; 201 with the `Me` resource and the session cookie. 403 `cross_origin`, 409 `invite_already_signed_in` (session and link both left as they are), 410 `invite_link_unusable`, 422 `password_too_short`, 429, 503 `unavailable`. |
| Remove a member | `DELETE /api/v1/members/{memberId}` | Owner | 204. 404 `member_not_found`, 409 `owner_cannot_be_removed`, 503. |

- **Owner only.** A member who is not the owner gets 403 `not_household_owner`.
- **One answer for a link that cannot be used.** Unknown, used, withdrawn, replaced, too old, or for an email that has meanwhile got an account: always 410 `invite_link_unusable`.
- **Nothing tells the inviter whether an email has an account.** The request stores the invite independently of whether the address has an account. Only the mail worker looks it up. The service reserves a place in the mail queue after its initial invite checks and before counting the mail limits. When the queue is full it returns 503. The worker later sends a join link, or a short message without a link if the address has an account. Such an invite can never be redeemed: joining re-checks the email inside its transaction. The mail is in the inviter's language, plain text and simple HTML. It carries no text the sender chose (decided after the security review): the inviter is named by their sign-in email address, the invited person by no name, and the subject names nobody. It states the link's lifetime in whole days, rounded up. The owner's address was typed at [[#First run|setup]] and never confirmed by mail.
- **The mail queues.** Password reset mail and invite mail each have a queue of their own: 16 places, the message being sent included, and 4 workers. A slow message, or slow mail of one kind, therefore does not hold up the rest. A send is bounded by `smtp.timeout` (10s, at most 1m), and the lookup of the address by 30 seconds. The queues live in memory. At a stop, a send under way is cancelled and the waiting messages are dropped, which takes at most 5 seconds. A "Send again" that is dropped or cancelled is recorded as not delivered. A process that is killed loses its queued messages and records nothing: a first invite then stays "Invited" with no mail, and the owner sends it again.
- **The ceiling.** Members and waiting invites together are at most five, the number of colour markers. Inviting counts them under an advisory lock, the members lock (`homeganizr.members`), and joining takes the same lock to choose its colour; the wait is at most 2 seconds (503 `unavailable` past that), like the places lock. A join also holds the `household` row (`FOR SHARE`) from before it adds the member until it commits, for [[live-updates#Real-time events|the version of `Me`]]: a time zone change, which writes that row, waits for the join and then counts for the new member. The order of locks in a join is the members lock, the invite, the `household` row, then the rows the join adds. A time zone change takes the `household` row, then every member's row through its trigger (`household_zone_moves_members`). Any other write to the `household` row (bringing tasks up to date, a change of the limits for agents) waits for a join in progress too, for at most the statement timeout.
- **Joining** looks the invite up by token hash, checks its expiry, takes the members lock, deletes the matching waiting invite and checks its expiry again. The same transaction creates the member with the first free colour, the credentials and the session. Any failure rolls it all back.
- **Withdrawing an invite** marks it with `deleted_at` and `deleted_by` under the [[product#Principles|deletion rule]]. Its link becomes unusable and the invite leaves the owner's list and the ceiling. A new invite to the same email can take its place. An invitation whose link simply runs out is still waiting and can be resent or withdrawn.
- **Removing a member** (Go code, `MemberRepository.Delete`) marks the row with `deleted_at` and `deleted_by` and empties it: no name, no time format, a fixed colour and language. Deleting one's own account runs the same code. The same transaction deletes their credentials (email and password hash), devices, sessions, password reset links, [[#Agent tokens|agent tokens]], [[#Connections of assistants|connections of assistants]] and [[#Two-step sign-in|two-step sign-in]] rows, their waiting email change and another member's waiting change to their address, the invite waiting at their address, and every withdrawn invite, since after a change of email nothing says which withdrawn invite was theirs. Invites and email changes are deleted before the credential, which avoids a deadlock with a join. It also clears the member's assignments and detaches their name from the occurrences they acted on and the tasks they deleted. The hub pauses their event delivery before commit. After commit, active sockets receive `session.ended`, and windows still connecting recheck their session and return to sign-in (see [[live-updates#Session checks]]). The owner gets `invites.changed` when a waiting invite goes. `deleted_by` and `removed_by` on rows that stay still hold the id, which points to the emptied row. The migration `00008_erase_removed_members.sql` did the same for members removed earlier, dropped `credentials.retired_at` and cannot be undone. What can still name the person is in [[deployment#Known limits]]. Inviting that address again creates a new member with their own credentials. The owner cannot be removed (409 `owner_cannot_be_removed`).
- **Deleting one's own account** (`deleteMyAccount`, `POST /api/v1/me/deletion`) is the same removal, asked for by the member with their password ([[product#Me]]). It is refused for the owner while other members remain (`owner_must_hand_over`) and for the last member (`last_member`), before the password is looked at. It has no MCP tool. An email tells the member afterwards.
- **Handing the household over** (`changeHouseholdOwner`, `PUT /api/v1/household/owner`) makes another current member the owner, with the owner's password ([[product#Handing the household over]]). Choosing oneself is refused (`already_owner`). It has no MCP tool. A household may do 10 an hour (the `owner_change` limit, [[#Sign-in limits]]). So the owner is not always the member who set the household up.
- **Owner-only writes hold the owner's row**, so each runs wholly before or after a handover: a time zone change, new agent limits, an invite sent again or withdrawn. A first invite gets the same result another way: it takes the members lock and checks the owner again. After a handover the former owner's request gets 403 `not_household_owner`. Two handovers at once, or a handover and a deletion, leave exactly one owner.
- **Removal locks** follow the order in [[scheduling#Tasks and occurrences]]. The removal takes the tasks lock (503 `unavailable`, with the tasks-busy text, past 2 seconds), locks the affected tasks in id order, then locks the member's row. The tasks lock also serializes undo of a closed occurrence. Completing a repeating task holds the acting member's row while closing the occurrence and opening its successor, so that change runs wholly before or after a removal.
- **A request racing a removal never answers 500.** Every write that names the acting member holds that member's row (`FOR KEY SHARE`, the lock a foreign-key check takes) before it writes, at its place in the lock order: creating a task after the tasks lock, editing and undoing after the tasks lock and the task's row, completing and discarding after the task's row, signing in before the session is created (with `FOR NO KEY UPDATE`, taken before the credential, because it also counts the member's [[#Remembered devices|devices]]), creating or revoking an [[#Agent tokens|agent token]] before the token's row, creating a [[#Password reset|password reset]] link before the link's row. Creating an agent token, choosing a new password from a reset link and the retiring of earlier links hold it with the stronger `FOR NO KEY UPDATE`, so they take turns with each other. So it waits for a removal under way and is then refused: 401 `not_signed_in` for the removed member's own writes, 401 `invalid_credentials` for their sign-in, 422 `member_not_found` for someone assigning a task to them.
- **Mail limits.** Three counts, kept with the sign-in limits ([[#Where the counts live]]), the same for "invite" and "send again". They are counted together or not at all:

  | Counted on | Limit | Window | Over the limit |
  |---|---|---|---|
  | The mailbox | 1 | 1 minute | 429 `too_many_requests` |
  | The household | `invites.household-mail-limit` (20) | 1 hour | 429 `too_many_requests` |
  | The household | `invites.household-daily-mail-limit` (30) | 24 hours | 429 `invite_daily_limit` |

  - Every 429 carries `Retry-After`. The app does not show it: each code has its own plain note ([[product#Members and invites]], "How often mail is sent").
  - **A refusal costs nothing.** When a later step refuses instead (`already_invited` or `household_full` found under the lock, the busy lock, an invite that is gone), every count is given back.
  - **Counted before anything looks the address up.** Whether the address has an account is known to the mail worker alone, after the answer, so a limit and its note say nothing about membership.
  - **A window starts at the first message counted in it** and is not a calendar hour or day. Two windows that follow each other can therefore put their messages close together: at most 30 messages in a window and at most 60 in any 24 hours.
  - **The mailbox.** For the count per mailbox, the local part of the address is cut at the first plus sign, so `kim+home@example.org` and `kim+work@example.org` are one mailbox (`mailboxKey`), and letters that differ only by case count as one. An address whose local part starts with the plus sign is taken whole. This is a counter key and nothing else: the invite stores the full address, tag included, and the unique index, "Already invited", the join and sign-in compare the full address.
  - **Without Valkey, a restart starts every count again**, the day included.
- **Sending again** (owner's decision). The earlier link stays usable until the mail server accepts the mail with the new one, or until its own end, whichever comes first.
  - An allowed resend stores the new link as pending, beside the earlier one, and queues the mail. The earlier link and its end date are untouched, and the answer shows them.
  - "Accepted" means that the send returned without an error; for SMTP that is the server's 250 reply after the message data. The worker then makes the pending link the invite's link, the earlier one stops working, then `invites.changed` tells the owner's windows to read the list again. This step is tried four times within five seconds; if every try fails it logs an Error and both links stay.
  - On a delivery error or a shutdown the pending link is dropped. The earlier link and its end date stay as they were. The delivery worker sets `delivery_failed` on the invite and sends `invites.changed`, so the owner's row says the email could not be sent ([[product#Members and invites]]). A shutdown counts as a failure for the "Send again" emails still queued. A process that is killed loses its queued emails and marks nothing.
  - `delivery_failed` is cleared in the statement that makes a later, accepted link the invite's link. A first invite's email never sets it: the mark says nothing about whether the address has an account.
  - A second resend while the first mail is unanswered replaces the pending link, so the link in the first mail never works.
  - An address that already has an account goes through the same steps. Its mail carries no link, and joining checks the address again. Treating it differently would tell the owner whether the address has an account.
  - A join by either link deletes the invite, so only one person can ever join with it. If the instance stops between the mail server's acceptance and the promotion, both links work until the earlier one ends or the owner sends again.
  - The mail limits count every send, a failed one included.
- **Accepting an invite** is limited as in [[#Sign-in limits]]: 20 tries per address, 200 per /48 and 10 per link an hour. A link lasts `invites.lifetime` (default 168h).
- **Events and logs.** `members.changed` and `invites.changed` (see [[live-updates#Real-time events]]). One Info line per change (`member invited`, `invite sent again`, `invite withdrawn`, `member joined`, `member removed`, and the worker's `invite email sent`), with ids only: never a name, an email or a token.

```mermaid
sequenceDiagram
    actor Owner
    participant API as Backend
    participant W as Mail worker
    actor Person as Invited person
    Owner->>API: invite (name, email)
    API->>API: store the invite, hash of the token only
    API->>W: queue the mail
    par Response
        API-->>Owner: 201, listed as invited
    and Queued delivery
        W->>W: check whether the email has an account
        alt no account
            W->>Person: mail with the join link
            Person->>API: token and a password
            API->>API: claim the invite, create member, credentials, session
            API-->>Person: signed in
        else has an account
            W->>Person: short mail, no link
        end
        opt The mail was a resend and the mail server accepted it
            W->>API: make the pending link the invite's link
            API-->>Owner: invites.changed, the window reads the list again
        end
    end
```
