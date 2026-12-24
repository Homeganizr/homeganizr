# Homeganizr app (Flutter)

The Flutter app that replaces the React app in `web/` once it has every feature. It targets the web first, then phones and tablets. It is online only: no local database.

Status: the project, the API client, the texts, the session, the live connection, the routes (with plain text in the place of each screen), the development origin and the CI job are in place. The sections marked "To complete" are for the work that follows.

## Commands

Run everything through `mise`, from any folder of the repository. Flutter and Dart come from `mise.toml`; install neither yourself.

| Task | What it does |
|---|---|
| `mise run app:setup` | Installs the packages that `pubspec.lock` names. Part of `setup`. |
| `mise run app:run` | Runs the app in debug mode on `APP_PORT`, with hot reload (`r`) and hot restart (`R`). |
| `mise run app:member` | Creates a household and its member on the running development backend, and prints the password. |
| `mise run app:generate` | Makes the API client, the texts, the providers and the JSON code. Part of `generate`. |
| `mise run app:fmt`, `app:lint`, `app:test` | Format; check format and analyse; test. Parts of `fmt`, `lint` and `test`. |
| `mise run app:build` | Web release in `build/web`. |
| `mise run app:build:sheet` | The same release with the component sheet, in `build/web-sheet`. |
| `mise run app:serve [folder]` | Serves a release build on `APP_PORT`. The default folder is `build/web`. |
| `mise run app:ios <simulator id>` | Debug build with the component sheet, installed on that iOS simulator. |

`app:ios` needs Xcode, which `mise` cannot provide. The native packages come through Swift Package Manager, so CocoaPods is not needed.

### Run the app against the backend

1. `mise run db:up` and `mise run migrate`.
2. `mise run dev`. It starts the backend, and the React app beside it.
3. `mise run app:run` in a second terminal. Open the address that it prints first, not the one that Flutter prints after it.
4. `mise run app:member`, once for each database. Sign in as `sam@example.test` with the password that it prints.

`APP_PORT` is 5180 in the main checkout. In a linked worktree it is `WEB_PORT` + 13000, so each worktree has its own.

`app:run` and `app:serve` use the same port: stop one before you start the other. A change to the route table needs a hot restart, because the router is built once. The links in emails lead to the React app, whose address the development backend knows.

## Layout

```
lib/
  main.dart, app.dart
  core/        api, session, live, query, routing, household, format, device, l10n. No screen code.
  design/      tokens, theme and shared widgets, one file for each. Imports nothing from core/ or features/.
  shell/       the frame, the menu, the not-found screen
  features/<area>/   auth, tasks, things, house, you, components_sheet
test/          the same folders as lib/, plus tool/
tool/          Dart scripts
```

- A feature never imports a screen of another feature.
- Import Material from `package:material_ui/material_ui.dart`. `package:flutter/material.dart` is deprecated, and its classes are different types with the same names.
- The analyser is strict (`analysis_options.yaml`). Lines are 120 characters long.
- Every dependency has a version range. Generated files (`gen/`, `*.g.dart`, `*.freezed.dart`) are committed and never edited. `mise run check-generated` fails when one is stale.

## The API client

`lib/core/api/gen/` is made from `api/openapi.yaml` by `swagger_parser` (`swagger_parser.yaml`). Import `core/api/gen/homeganizr_api.dart` for the types and `core/api/api.dart` for the client:

```dart
final now = await ref.watch(apiProvider).now.getNow();
```

- **The session** is an HttpOnly cookie that the browser keeps and sends. Dart code never sees it. Do not store a token.
- **Language.** Each request names `currentLanguageProvider` in `Accept-Language`.
- **Failures** are a `RequestFailure` (`server_message.dart`): `ServerMessage` for a refusal, with `text` already in the person's language, `status`, `code` and `field`; `UnexpectedAnswer` for an answer without the contract's error shape; `NoAnswer` for a lost connection. None of them holds a body. Do not log a request or an answer.
- **Unknown values.** An enum of the contract is a sealed class. A value that this build does not know is an `…Unknown`, so a `switch` needs a case for it. Compare with the constants: `member.language == Language.fr`.
- **Dates** (`2026-12-05`) are strings. They are calendar days: a `DateTime` in the device's time zone could show the day before.
- **Absent and null.** A field left out of a request object is not sent.
- **Clashes.** The contract has a `TimeOfDay`, as Material has: use `hide` or a prefix. The contract's `Error` is `Error2`; `ServerMessage` replaces it in the app.
- **Live messages** go through `readLiveMessage` (`live_message.dart`). It gives null for a broken frame and `WSMessageUnknown` for a type that this build does not know. Ignore both.

## Texts

The catalogues of the React app, `web/src/locales/<language>.json`, are the source. `tool/l10n.dart` turns them into ARB files, and `flutter gen-l10n` turns those into Dart, all in `lib/core/l10n/gen/`.

`screens.now.title` is `context.l10n.screensNowTitle`: join the parts of the key, and start each part after the first with a capital. An underscore counts as a separator too. Values are named arguments: `context.l10n.appTitleWithPage(page: page)`. All are strings except `count`, so write a number or a date in the person's language first.

**To add a text:**

1. If the React app has it, use its key.
2. If not, add it to `lib/<folder>/l10n/en.json`, `fr.json` and `es.json` beside the code that shows it (for example `lib/features/tasks/l10n/en.json`), in the i18next format. A key may not exist in the shared catalogues too.
3. Run `mise run app:generate`.

The script fails when a language lacks a key, when the variables or tags differ between languages, and for i18next syntax that it cannot convert. Plurals use i18next's endings (`_one`, `_other`, and `_many` where the language has it).

A text with tags, such as `Signed in as <b>{{name}}</b>`, goes through `richText` (`core/l10n/rich_text.dart`), which gives each tag its style or its link. Never show such a text in a plain `Text`: it holds invisible marks.

## Fonts

| Family | Weights | Use |
|---|---|---|
| `Bungee` | 400 | `--font-display` |
| `Atkinson Hyperlegible` | 400, 700 | `--font-body` |
| `Silkscreen` | 400, 700 | `--font-pixel` |
| `Atkinson Hyperlegible Ext` | 400, 700 | Fallback only: the letters outside basic Latin |

- Flutter does not join two files into one family. Every text style names the `Ext` family in `fontFamilyFallback`.
- The files are the React app's own, unpacked to TrueType by `tool/fonts.dart`.
- The family `Roboto` in `pubspec.yaml` is Atkinson Hyperlegible under another name. Without a family of that name, the web engine downloads Roboto from Google at start-up.
- Flutter on the web cannot use the computer's fonts. For a character that no family has, the engine loads a font from `web/fallback_fonts/`: emoji, symbols, Greek and Cyrillic. Other scripts show as boxes. After a change of Flutter version, run `dart run tool/fallback_fonts.dart` in `app/`; a test fails until you do.
- The Material icon font is not in the app, so `Icons.…` draws nothing.
- The font licences are on the licence page (`core/licences.dart`).

Nothing loads from another host at run time. Keep `--no-web-resources-cdn` on every web build and run.

## Web

- Addresses are paths (`/now`), not fragments. A server must answer an unknown path with `index.html`, and a missing file with 404. An `index.html` in the place of a missing font makes the engine report a broken font.
- The semantics tree is on from the start (`main.dart`). Screen readers and the browser tests read it; the page itself is a canvas.
- The renderer is CanvasKit, Flutter's default. The other one, skwasm, needs a second compiled copy of the app, because CanvasKit must stay for browsers without WebAssembly garbage collection. To draw in a separate thread it also needs two more response headers from the server. Look at it again if a screen is measured to be slow.
- `tool/web_origin.dart` puts the app and the API on one origin in development. It listens on loopback only, forwards to one fixed server, and passes `Origin` and `Host` on unchanged, so the server's check of them works as in production. Flutter's own proxy cannot forward a WebSocket.

## The component sheet

`/components` shows every shared widget. A debug run has it. A release has it only with `--dart-define=COMPONENT_SHEET=true`, and then opens on it, without a server and without sign-in. `core/build_flags.dart` holds the flag.

## Design system

`lib/design/` holds the look of the app: import `design/design.dart` and nothing else from it. The reference is the React component sheet. The widgets hold no words, no data and no route: they get each text from the screen.

### Tokens

- Two levels, in `tokens.dart`, as in `web/src/styles/tokens.css`. `ArcadePalette` holds the raw colours. `ArcadeColors` holds the roles. A widget reads a role: `context.colors.stateLit`.
- A raw colour in any other file fails `test/design/raw_colours_test.dart`. A value that differs from `tokens.css` fails `test/design/tokens_test.dart`: change both files together while both apps exist.
- Sizes are constants: `ArcadeSpace.s3`, `ArcadeDepth.md`, `ArcadeRadius.sm`, `ArcadeMotion.press`, `ArcadeBreakpoints.wide`. Ask `context.isWide` (640px) and `context.isComputer` (1000px) for the layout.
- Text styles come from `context.type` (`body`, `small`, `h2`, `label`, …). Each has the fallback fonts. Show a text with `ArcadeText`, not `Text`: it takes exactly the height of the design's lines.
- `context.reducedMotion` is true when the person asked for less motion. A movement then happens at once; a running bar is not shown.

### Widgets

| File in `design/widgets/` | Widgets |
|---|---|
| `button.dart` | `ArcadeButton`, and `ArcadeButton.link` for a link that looks like a key |
| `text_input.dart`, `select.dart`, `time_zone.dart` | `ArcadeTextInput`, `ArcadeSelect`, `TimeZoneRow`, `TimeZonePicker` |
| `checkbox.dart`, `toggle.dart` | `ArcadeCheckbox`, `ArcadeToggle` |
| `segmented_control.dart`, `option_cards.dart` | `SegmentedControl` (and `.multiple`), `OptionCards` |
| `task_card.dart`, `undo_row.dart`, `list_row.dart` | `TaskCard`, `UndoRow`, `ArcadeRow` with `MemberMark`, `Tag` and `HandleKey` |
| `chip.dart`, `time_plate.dart`, `schedule_plain.dart` | `ArcadeChip`, `TimePlate`, `SchedulePlain` |
| `type.dart`, `section_header.dart`, `page_head.dart`, `panel.dart` | `Heading`, `SmallLabel`, `Logo`, `SectionHeader`, `PageHead`, `Panel` |
| `note.dart`, `loading.dart`, `empty_state.dart` | `Note`, `NoteRegion`, `NewVersionNote`, `LoadingLine`, `EmptyState` |
| `dialog.dart` | `showConfirmation`, `showArcadeDialog`, `ArcadeDialog` |
| `page_scroll.dart` | `PageScroll`: the scrolling page of a screen. Every screen puts its content in one, in a `Scaffold` |
| `nav_key.dart`, `page_grid.dart` | `NavKey`, and `PageGrid`: the surface of a page, whose text can be selected (`PageScroll` has it) |

### Behaviour

- `base/pressable.dart` is the behaviour of everything that can be pressed: pointer, Space, Enter, hover, focus ring, busy. Do not use `InkWell`, `GestureDetector` or a Material button for a control.
- **Disabled and busy differ.** `onPressed: null` is disabled and takes no focus. `busy: true` is a request on its way: the control keeps the focus and does nothing.
- **One press, one request.** Two presses can come before the next frame, when nothing shows busy yet. Send through `OnceGuard` (`once_guard.dart`), and give its `busy` to the control. `showConfirmation` does this by itself.
- `PageScroll` holds the focus while no control has it. So Page Down, Space, Home and End scroll from the start, a tap beside a field closes a phone's keyboard, and the page takes the focus of a control that goes away.
- A note that comes and goes stands in a `NoteRegion` that is always there, so that a screen reader hears it. Its `gap` is the room above the note: do not put the region in a column with a `spacing`, which counts while it is empty too.
- A symbol is a shape in `icons.dart`, not a letter: a letter that no font has shows as an empty box.
- `base/web_press_web.dart` works round Flutter's web engine, which holds back a press for up to 200 ms while the semantics tree is on. Read its comment before a change of Flutter version, and try a quick click on the sheet after it.

### Names for tests

Each control needs an `id`. The widget puts its kind before it, and the browser gets the whole as the attribute `flt-semantics-identifier`. An `id` is in English, does not change with the language, and is used once on a screen.

| Name | What it is |
|---|---|
| `button.save`, `link.house` | A button, a link |
| `field.email` | A text field. Its error is in `note.field.email` |
| `checkbox.paused`, `toggle.agents` | A checkbox, a toggle |
| `select.room`, `select.room.list`, `select.room.garage` | A select, its open list, an option (by its value) |
| `choice.kind`, `choice.kind.one` | A segmented control or option cards, and an option |
| `row.<id>`, `checkbox.done.<id>`, `link.task.<id>`, `button.discard.<id>`, `button.undo.<id>` | A task row and its controls |
| `link.<row id>`, `handle.<id>` | The name of another row, and the handle that moves it |
| `link.nav.now` | A key of the menu |
| `dialog.delete`, `button.delete.keep`, `button.delete.confirm` | A confirmation and its keys |
| `heading.<id>`, `note.<id>`, `loading.<id>` | A heading, the place of a note, a loading line |

In Playwright: `page.locator('[flt-semantics-identifier="button.save"]')`. In a widget test: `find.bySemanticsIdentifier('button.save')`.

### Add a widget

1. Make one file in `design/widgets/` and export it from `design.dart`. Draw boxes with `Face` (`base/face.dart`): it draws the slab, the bevel, the glow, the dashed edge and the focus ring as the CSS does, and it animates them.
2. Wrap what can be pressed in `Pressable`. Give it an identifier, a label and a role.
3. Let it grow: no fixed height around a text. Add it with long French words to `test/design/wrapping_test.dart`, which tries it from 260px and with text twice as large.
4. Show it on the component sheet, in each of its states (`features/components_sheet/`).
5. Write its test in `test/design/widgets/`. `test/design/support.dart` has the helpers.

## Session and live connection

**Who is signed in** is `sessionProvider`: `SessionUnknown`, `SignedOut` or `SignedIn`. A screen behind the gate reads `meProvider`. Change the session only through `ref.read(sessionProvider.notifier)`:

| Call | When |
|---|---|
| `signIn(...)`, `signOut()` | The keys of those names. |
| `enter(send)` | Any other request whose answer sets the session cookie: joining, confirming a household. |
| `updated(me)` | A save brought back the member. An older version, or another member, is ignored. |

- A session has a number (`SessionEpoch`). Everything that belongs to the last session is dropped when the number changes, and a late answer to it changes nothing. A write that acts after its answer checks this first: `final same = ref.read(sessionEpochProvider).mark();` before the request, `if (!same()) return;` after it.
- A 401 with the code `not_signed_in` ends the session, unless the request belongs to an earlier one. No screen handles it.
- `liveUpdatesProvider` keeps one WebSocket open while somebody is signed in, and tells the queries what changed. A message never carries the new content, except the member's own `me.updated`. The rules are in `docs/live-updates.md`.

**A query reacts to a live event** when it names the event:

```dart
Answer<TaskList> build() => query(rereadOn: {LiveEvent.tasks, LiveEvent.places});
```

The sign-in work still adds: a language choice that waits for its save, the notice between tabs before "Sign out everywhere else", and the jobs before a sign-out (`Session.signOut` marks the place).

On phones, storage lasts only while the app runs, and the device does not know the household's time zone (`core/device/device_other.dart`). The work on the phone apps replaces both.

## Routes and queries

### Add a route

Each feature exports its list of routes from `features/<area>/routes.dart`, and `core/routing/router.dart` joins the lists. Replace the `PlaceholderPage` of an address with its screen:

```dart
screenRoute('/tasks', (context, state) => const AllTasksScreen()),
```

- Use `screenRoute`, not `GoRoute`: screens change without a slide.
- The routes of tasks, things and house stand behind the gate. Such a screen is built only when a member is signed in. Nobody signed in: the gate leads to `/signin?from=<address>`, and the sign-in comes back. The router does both; a sign-in screen does not navigate.
- A fixed address stands before one with a parameter: `/tasks/new` before `/tasks/:taskId`.

### Links from an email

`/confirm`, `/join` and `/reset-password` carry a secret after `#`. It never reaches the router, and it leaves the address when the app starts. The sign-in work reads it once in `main.dart`, before `runApp`, and holds it in memory only. Never log it, store it or put it in an address.

### Fetch something

A read is a class with the `Query` mixin (`core/query/query.dart`), in `features/<area>/`:

```dart
@riverpod
class TaskLists extends _$TaskLists with Query<TaskList> {
  @override
  Answer<TaskList> build() => query(rereadOn: {LiveEvent.tasks, LiveEvent.places});

  @override
  Future<TaskList> read(HomeganizrApi api, CancelToken cancel) => api.tasks.listTasks(cancelToken: cancel);
}
```

- The screen watches `taskListsProvider` and gets an `Answer`: `data`, `failure`, `reading`. Show `data` whenever it is there. For a failure, `errorView(answer, language)` says what to show, and "Try again" calls `tryAgain()`.
- The options of `query` are documented on it: `staleAfter`, `followsLanguage` for sentences that the server made, `dayOf` for an answer that depends on today, `needsSession: false` for a public read.
- After a write, call `reread()`, or `put(data)` when the write brought the new content back. Do not use `ref.invalidate`: it drops the answer on screen, and the screen goes empty.
- Name a provider after what it holds (`TaskLists`), not after the screen. Riverpod adds `Provider`.
- A write is a plain method that calls `apiProvider`. Riverpod tries nothing again by itself (`main.dart`).

### Shared data and helpers

| Need | Use |
|---|---|
| The household's day, as `2026-12-05`. Null when the device does not know the time zone | `householdDayProvider` |
| The household's members | `householdMembersProvider` |
| The places as a tree: rooms, path, room of a place | `householdPlacesProvider`, `PlaceTree` |
| A day, a time or a list in the member's language and time format | `formatProvider` |
| Search without accents | `fold` (`core/format/fold.dart`) |
| One press, one request | `OnceGuard` (`design/once_guard.dart`) |

## Tests

- Tests mirror `lib/`. Tests of the scripts are in `test/tool/`.
- A test of code that calls the API replaces the adapter of `dioProvider` (`test/core/api/api_test.dart`).
- `test/core/support.dart` has a server, a socket and a clock that the test holds. `coreTest` starts it, `core.wait(duration)` moves the time, and `Held` keeps an answer back until the test gives it. Await a request with `core.done(...)`: a plain `await` never ends, because the time stands still. Copy `test/core/query/example_test.dart` for the first test of a screen.
- One press, one request: each control that sends has a test that presses twice and counts the requests.

To complete: widget tests with the theme and the texts.
