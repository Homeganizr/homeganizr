---
title: Frontend architecture
tags:
  - architecture
---

# Frontend architecture

Status: The Flutter app and its component sheet are implemented. The app replaced the earlier React app on 2026-12-24 (owner's decision); nothing of that app remains in the repository. It runs in a browser, and on phones and tablets from the same code.

Part of [[architecture]]. See [[design-brief]] for the visual design and [[translations]] for the catalogues.

This note says what the app must do and why. How the code is laid out, the patterns every screen follows and the commands are in `app/README.md`, beside the code: read it before changing the app. When the two disagree, report it.

```mermaid
flowchart LR
    contract[api/openapi.yaml] -->|mise run generate| client[generated client]
    catalogues[app/l10n/*.json] -->|mise run generate| texts[generated texts]
    client --> query[queries: one per read]
    live[one WebSocket] -->|names of events| query
    query --> screen[screens]
    texts --> screen
    design[app/lib/design: tokens and widgets] --> screen
    session[session: who is signed in] --> query
```

## Formatting

`dart format` formats the app at 120 characters a line (`mise run app:fmt`; `mise run app:lint` checks it and runs the analyser, which is strict). Prettier formats only the browser tests in `e2e/`. Generated files (`gen/` folders, `*.g.dart`, `*.freezed.dart`) are committed and never edited. In CI these are the `app` and `scripts` jobs ([[workflow#The ci gate]]).

## Icons

The SVG files in `assets/` are the source of every icon ([[design-brief#The app icon]]): the icon, its foreground alone, its grey form, the favicon and the unused alternative. `mise run app:icons` makes every size for iOS, Android and the web from them, and a test fails when the images and the sources differ. Never edit the images by hand. The script accepts only the SVG forms it knows, and a colour must be written with six digits. A change in `assets/` runs the app's CI jobs.

## Theming

- Two levels, in `app/lib/design/tokens.dart`: `ArcadePalette` holds the raw colours, `ArcadeColors` holds the roles (action, state, focus, surface, text) that point at them.
- Widgets read roles only (`context.colors`), never raw colour values. A test (`app/test/design/raw_colours_test.dart`) fails on a raw colour in any other file.
- Sizes, depths, radii and durations are constants in the same folder. A press, a slab's depth and a focus ring are drawn once, in the shared base widgets, so every control moves the same way.
- The component sheet at `/components` shows every shared widget in each of its states. It exists in a development run; a release build has it only when built for it (`mise run app:build:sheet`). The server health readout lives there, not on the app screens.
- A colour variant is a new set of palette values. Shapes, depth and type stay the same across variants.
- **The page is a canvas in a browser.** Flutter draws it, so the browser's own text search, text selection outside the page surface, and print do not apply as on an ordinary page. Screen readers and the browser tests read the semantics tree, which is on from the start: every control carries a label, a role and a stable name for tests ("Names for tests" in `app/README.md`). The fonts are bundled; a character that no bundled font has shows as a box ([[translations]]).

## Frontend data

| Kind of state | Where it lives |
|---|---|
| Server data (tasks, occurrences, places, items, members) | Queries: one provider per read (Riverpod, with the `Query` mixin of `app/lib/core/query/`), filled through the client generated from the contract. A screen shows the query's answer; no second store holds a copy. |
| Live updates | One WebSocket connection while a member is signed in. A message names what changed and never carries the new content, except the member's own `me.updated`. A query names the events it follows, and is read again when one arrives. Each connection's first `hello` reads again what is on screen, the very first connection included, since a screen may have read its data before the connection was ready ([[live-updates]]). |
| Member actions (complete, discard, undo) | They send a request and show an intent over the server's list. A refusal updates the intent, and Undo sends a second request. Only reads write the lists. |
| A change shown before the server answers (reorder, counting, a checkbox) | An overlay on the query's data, kept while a read lands meanwhile and dropped on a refusal, with a plain note. |
| Any button or form that sends a request | One press, one request (owner's rule, 2026-12-06). A fast double click, Enter pressed twice, or Enter then a click sends exactly one request: the control guards synchronously with `OnceGuard`, because two presses can arrive before the next frame shows busy. Each such control has a test that presses twice and counts the requests. |
| Filters and current view | The address, so that back, reload and shared links work. Addresses are paths (`/now`), not fragments. |
| Form input | Local to the form until saved. Save sends exactly what the fields hold at the press. |
| Who is signed in | The session (`sessionProvider`), read from `GET /api/v1/me`, and nowhere else. On a server that has no household yet, every address opens the setup screen (`/setup`, [[tenancy#First run]]), except `/server` on a phone or a tablet; once it has one, `/setup` opens Now, or sign-in for a signed-out visitor. Signed-out visitors can use sign-in, the join screen of an invite (`/join`) and the two [[product#Forgotten password|forgotten-password]] screens (`/forgot-password`, `/reset-password`). A link's secret comes after `#`: it is taken before the app starts, removed from the address at once, held in memory only, and never logged or stored. The household routes stand behind a gate that requires a signed-in member and comes back to the address after sign-in. An answer `not_signed_in` ends the session and shows sign-in, unless its request belongs to an earlier session. |
| What belongs to a member | Every session has a number. When it changes, everything that belonged to the last session is dropped: answers, typed text, open dialogs, pictures in memory. A late answer to an earlier session changes nothing, and a write that acts after a wait checks the session it was pressed in, so nothing of one member is shown or sent under the next ([[tenancy]]). |
| Before a sign-out | Work still waiting (item counts, a place order, a picture being sent) is sent first, for at most 3 seconds; what may not have been saved is said on the sign-in screen, naming no item and no person ([[product#Joining and signing in]]). |
| Device preferences (the language before sign-in; later: colour variant) | The device's storage. A signed-in member's language is saved with their account (`PATCH /api/v1/me`) and copied to the device. Until the server confirms, the choice is kept as pending for that member and wins over what the server sends ([[live-updates]]). |

How the code is organised (owner's decisions of 2026-12-06, carried over to Flutter):

- **Reads live in their own files, never in screens.** A feature is one folder in `app/lib/features/`; data that several features show (members, the tree of places, the household's day) is in `app/lib/core/household/`. A provider is named after what it holds, and the provider is the key: nobody writes a cache key by hand.
- **A query states what it follows.** The live events, whether its answer depends on the language (sentences the server made) and whether it depends on today are declared where the query is built, not kept in a list of exceptions elsewhere.
- **Order and lists come from the server.** A screen does not sort or count; the two exceptions are the Who and Room filters and the search of places already read, which run in the app.
- **A list only ever holds what its read returned.** Now, Upcoming and All tasks each hold what their endpoint answered; what this window has asked for (complete, discard, undo) is laid over it as an intent. After a write the query is read again, or given the content the write brought back.
- **A new agent token never enters a query.** It is shown once in its dialog and dropped when the dialog closes ([[mcp#Member access]]).
- **A failed later read keeps the content.** The screen shows what it has with a note and "Try again", which stays in place and is marked busy while the retry is on its way, so keyboard focus is not lost. Two places differ: the panels of House say nothing while they have a list, and Find takes its results away when a search fails.
- **Writes, forms and dialogs follow one pattern each**, described under "How a write and a form are built" in `app/README.md`.

Scheduling rules exist only on the server. The editor's plain sentence and next-dates preview come from a preview endpoint, so the rules are never written twice. The endpoint is `POST /api/v1/schedule/preview` (MCP tool `preview_schedule`): it takes a schedule and returns the sentence, the note under it and up to three next dates. On creation, the preview accepts the same [[scheduling#Starting from an earlier completion|last-done input]] as the save. Schedule edits wait for a pause in typing before making a request, and the previous preview stays visible while the next one loads.

The [[product#Done before|completion history]] follows the live task while the form keeps its own draft.

The Now screen uses the household's time zone and the server's clock to read again at the household day boundary ([[product#When a day ends]]). On a device that cannot resolve the time zone, it asks the server instead.

The Go server serves the web build as static files, on the same address as the API ([[architecture]]); go_router shows the public and signed-in screens.

**On a phone or a tablet** the same code runs as an app. Files that only a browser or only a device can serve come in pairs (`…_web.dart`, `…_other.dart`), and nothing else may depend on the browser. What differs there (the household's server address, how the session is held, the camera, the label) is described in `app/README.md` and in [[tenancy]].

## Places and items

What members see is in [[places]]; the database side is in [[tenancy#Places and items]].

- **Places are one list.** It only ever holds what `GET /api/v1/places` returned. `places.changed`, and every write to a place once it settles, reads it again.
- **Reordering is an overlay**, per parent, on the server's list (`features/things/places/`). It is sent after 300 ms without a new move, so a held arrow key is one request, and presses made while a request is pending fold into the next one. A waiting order is sent at once when the screen is left, the page is hidden, or the member signs out. A refused reorder drops the pending order with a plain note. An order of more than 1,000 places can be lost if the window closes while it is being sent.
- **Items** have queries for the items of a place, one item, the search, and the two lists (`features/things/items/`). A place's list is paged. `items.changed` reads them again; so does `places.changed`, because a deleted place moves its items.
- **Counting has a queue** (`features/things/items/counting.dart`). Presses on "+" and "−" show at once and are sent as one change 700 ms after the last press, one request per item at a time. What is pending is sent when the screen is left, the page is hidden or closed, and before a sign-out. A failure drops what was pending and says so in a plain note.
- **Pinned keys.** In the task editor and the item form, a control that takes focus or is pressed is scrolled clear of the keys pinned at the bottom.
- **Find** waits after the last key, keeps the previous results on screen while the next ones load, and lives in the address (`?q=`).
- **The lists** keep their tab in the address (`?tab=low`).
- **The place choice** is one picker, for items, places and the task editor (`features/things/place_picker/`): one level at a time, with a search over the places already read.
- **The label** (`features/things/label/`) is made as a PDF on the device, with its code holding the place's address on the household's own server. In a browser it is printed from a hidden frame, or saved where the browser cannot print; on a phone it goes to the system's share and print sheet.
- **Pictures** come with the place, the item, the row or the result that has one, as `picture {id, width, height}`, and are shown from `GET /api/v1/pictures/{pictureId}` in its large or small size, with the member's session. A changed picture has a new id. A picture chosen for a new item is held in the form and sent after the item's first save. Nothing is sent under a session that is over, and no picture stays readable in the app after sign-out. An answer 413 without the app's own error code comes from something in front of the server and gets its own text, with no retry.
- **Returning after sign-in** accepts only a path of the app's own (`app/lib/core/routing/return_path.dart`); anything else goes to Now.

## Items on a task

- The item choice of the task editor reuses the search and the place browsing of Things ([[places#Choosing an item]]).
- An open item reads again on `tasks.changed` and when the household's day turns, since its "Tasks" panel shows next dates. An open task reads again on `items.changed` and `places.changed`.
- A task opened from an item, or an item opened from a task, keeps the way back to where it was opened from. Chosen items not yet saved are read one request each on a live event.

## The Me screen

What belongs to one member is on Me (`/me`), and House keeps the household ([[product#Me]]).

- **The member key** shows the member's initial in their colour: in the top bar on a phone, in the rail on a computer. The rail keeps its own "Sign out".
- **Panels** are the page sections House used, numbered again on both screens. An address of House with the anchor of a moved panel is sent to Me.
- **The confirmation page** of an email change is public, like the reset page: the token comes after `#`, is taken before the app starts and is held in memory only.
- **Live.** `email_change.changed` makes the Email panel read again.
- **Two-step sign-in** ([[product#Two-step sign-in]]) is the fourth panel. It reads its state from `GET /api/v1/me/two-step`, not from the `Me` resource, and reads again on `me.updated`. The QR code is drawn on the device from the link the server gives; nothing is sent elsewhere. On a phone or a tablet, "Open in an authenticator app" opens that `otpauth` link, the only kind of link it may open. The secret and the recovery codes live in the panel's state only and are gone when it closes.
- **The code step** at sign-in and after a password reset is its own screen. The proof from the password step is held in the screen's state only, on the web and on phones; on a phone the second-step cookie is kept in memory, never in the stored server record, and dropped when a session starts or the server changes.

## Reminders on a phone or a tablet

The notifications of [[product#Notifications]] are planned on the device, in `app/lib/core/reminders/`. Nothing on the server knows them.

- **Packages.** `flutter_local_notifications` shows and schedules them; `workmanager` runs the background refresh. Neither needs a key of a cloud service, and the app has no push entitlement.
- **What it reads.** The operations the screens already use: Now, Upcoming and the two item lists. There is no operation of its own.
- **The plan.** Today and the next 6 days, at most the 60 nearest notifications (an iPhone keeps 64). Each fresh read while the app is open, each return to the front and each background refresh replaces the plan.
- **The background refresh.** Android: about every 4 hours when there is a network; a notification can then come late, up to about an hour. iOS: the `fetch` background mode with one task identifier, at most every 4 hours and when the system decides. It stops 7 days after the app was last opened ([[tenancy#How long a session lasts, and how many]]).
- **Android.** The app declares `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `VIBRATE`, `WAKE_LOCK` and `ACCESS_NETWORK_STATE`, with no exact alarm and no foreground service. After a restart of the phone, task and summary notifications whose time has passed are dropped before any is shown; the one about things is still shown. The release build keeps the notification icon.
- **The choices** are kept on the device, for one member on one server, with the identifiers of the items the device has spoken of (no names; past 200 items in a list, one that leaves and comes back is not seen as new) and the time of its last read. Signing out, another server or another member deletes them; every planned notification is cancelled whenever the session ends, and a background refresh running at that moment takes its own plan back.
- **The web build** has none of this and shows no panel.

## An app too old for the server

What members see is in [[product#Live updates]]; the server's side is in [[architecture#HTTP server rules]].

- **The app's version.** On a phone or a tablet it is read from the installed app (`package_info_plus`). The web app uses the release it was built for. A web build that is not a plain release (a development build) sends no version and is never blocked.
- **Sending it.** Every request carries the header `Homeganizr-App-Version`; the live connection carries `app_version` ([[live-updates#The app's version on the connection]]).
- **Learning the minimum.** `GET /api/v1/health` states `minimum_app_version`, before sign-in and before the first run. The app compares at its start and each time it asks for the health answer again ([[#A server older than the app]]), and any answer 426 `app_too_old` leads to the same state.
- **The block** is held in memory and replaces the router, so no screen stays behind it. While it stands the client refuses to send anything, and the live connection is not retried. A 426 never ends the session.

## An update that is only recommended

What members see is in [[product#Live updates]].

- `GET /api/v1/health` may state `recommended_app_version`. The app reads it with the health answer: at its start, after a change of server, and again when the live `hello` names another version, so an open app learns a new value right after its server is upgraded.
- `UpdateSlot` (`app/lib/shell/`), beside the slot of a new web version, shows the note on phones and tablets only, after sign-in, when the installed app is older. It never shows in a browser or when the field is missing, and the block of an app too old wins over it.
- "Not now" is kept on the device under `homeganizr.update.dismissed`, per recommended version and not per server; a higher version shows the note again.

## A server older than the app

- **One list.** `ServerFeature` (`app/lib/core/server/server_feature.dart`) names each part of the app that a server may lack, with the first server release that has it. Today there are eight. Three are `0.0.9`: changing the profile, the email and the password. Five are `0.0.10`: two-step sign-in, deleting the account, "Make owner", connecting an assistant, and the page of connection instructions. Every operation the app calls was compared with the released contracts from `0.0.7` on; three newer ones need no entry because they can only follow something a newer server sent (confirming an email change from its link, the code step after a 202, and turning off another member's two-step sign-in, whose key needs a field).
- **Asking.** `serverHasProvider(feature)` compares with the `version` of the health answer. It is false only when the server states a plain release number that is lower. A development build, a pre-release, and a server that has not answered yet count as new enough, so a panel can send one request to an old server before it switches.
- **Showing.** A panel shows `ServerTooOldNote` in place of its content and sends no request. A single key is hidden without a note ("Make owner"). In the Agents panel one note covers the address and the link to the instructions; tokens stay usable. The Email panel keeps the member's current address above its note.
- **Sending.** A new field on a request that older servers know goes through `ref.ifServerHas(feature, value)`, which leaves it out for a server that would refuse it. Nothing uses it yet.
- **After an upgrade.** When the live `hello` names another version than the one the app knows, the app asks for the health answer again, once per `hello`, so the notes go away without a restart.
- **The oldest server.** The constant `oldestServer`, beside the list, names the oldest server the app can read at all, with its reason: `0.0.7`, since an older server sends a task without `places` and `steps`. Raise it only when the app comes to require something from every answer that older servers do not send. The client fills `ServerTooOld` from the raw health answer, so that the very first releases, whose health answer has fewer fields, are recognised too. Below the constant one screen replaces the router, as for an app too old, and only the health request is sent. The app asks health again when it comes back to the front and on "Try again", which stays busy until the question in flight has answered and gives up after 10 seconds. Once the server is new enough the app carries on, and every read that was held back is asked again by itself. The background refresh of reminders on a phone asks for the health answer first, and sends nothing else to a server that is too old; planned reminders stay. "Change the server" (phones and tablets) does not sign out at the old server, since nothing else may be sent. An app too old for its server wins when both apply. Above the constant the app is never blocked because its server is old.

## Crash recovery

`CrashBoundary` (`app/lib/shell/crash.dart`) reports a failure the app cannot recover from and shows the [[product#Screens in v1|crash recovery screen]] in place of the frame. It uses the texts already loaded and focuses the heading when it opens. In a browser, Reload retries the current page. On a phone there is no page to load again, so the app starts again from its first screen. Back to Now opens `/now` afresh and goes through the usual session checks.

## What is checked, and what is not

- Widget tests open the whole app with only the server, the socket and the clock replaced; each screen has its cases for content and order at phone and computer width, loading, empty and failed, each live event it follows, and one press, one request.
- The browser tests in `e2e/` drive the release build inside the real server, in Chromium only (owner's decision, 2026-12-23) ([[development#Browser tests]]).
- Not checked by any test today: other browsers, a real screen reader, the whole app by keyboard alone in a real browser, and every order of language save, live message, read, sign-out and sign-in at once (the earlier app had a test of about 24,500 such orders; the Flutter app tests the single orders).
