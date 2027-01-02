# Homeganizr app (Flutter)

The app of Homeganizr. It targets the web first, then phones and tablets. It is online only: no local database. In production, the Go server serves its web build. On a phone, the member gives the address of that server.

## Commands

Run everything through `mise`, from any folder of the repository. Flutter and Dart come from `mise.toml`; install neither yourself.

| Task | What it does |
|---|---|
| `mise run dev` | Runs the backend and the app together, in debug mode, at `http://localhost:$APP_PORT`. In a terminal, `r` is a hot reload and `R` a hot restart. |
| `mise run app:member` | Sets up the household of the running development backend, with one member, and prints the password. |
| `mise run app:setup` | Installs the packages that `pubspec.lock` names. Part of `setup`. |
| `mise run app:generate` | Makes the API client, the texts, the providers and the JSON code. Part of `generate`. |
| `mise run app:fmt`, `app:lint`, `app:test` | Format; check format and analyse; test. Parts of `fmt`, `lint` and `test`. |
| `mise run app:build` | The web release, in `build/web`. |
| `mise run build:web` | The same, then copied to where the Go server embeds it. Part of `build`. |
| `mise run app:build:sheet` | A release with the component sheet, in `build/web-sheet`. |
| `mise run app:serve [folder]` | Serves a release build on `APP_PORT`, compressed with gzip and with an `ETag` for each file, as a real server does. The default folder is `build/web`. |
| `mise run app:ios [simulator id]` | Debug build for the iOS simulator. With an id, it is also installed there. `--sheet` builds the component sheet. |
| `mise run app:ios:release` | Release build for iPhone and iPad, without a signature. |
| `mise run app:ios:testflight` | Builds a signed App Store IPA and uploads it to TestFlight. See "TestFlight". |
| `mise run app:ios:testflight:build`, `…:upload` | The two halves of it: the IPA alone, in `build/testflight`; the upload of the last one. |
| `mise run app:android` | Debug APK, in `build/app/outputs/flutter-apk`. `--sheet` builds the component sheet, `--only android-arm64` builds for one processor type alone. |
| `mise run app:android:release` | Release APK, in the same folder. |

The phone builds need tools that `mise` cannot provide. See "Phones and tablets".

### Run the app

1. `mise run db:up` and `mise run migrate`.
2. `mise run dev`. Open the address that it prints first, not the one that Flutter prints after it.
3. `mise run app:member` in a second terminal, once for each database: a server has one household. Sign in as `sam@example.test` with the password that it prints.

`APP_PORT` is 5180 in the main checkout. In a linked worktree it is one of the ports of that worktree in `.env`. The links in development emails lead there.

`dev` and `app:serve` use the same port: stop one before you start the other. A change to the route table needs a hot restart, because the router is built once.

### The release

`tool/release.sh <version>` makes the web release in `build/web`. `mise run app:build` and `backend/Dockerfile` both call it. It gives the app its version, and it removes the files that the app never asks for. There is no service worker, so an old build can never be served after an upgrade.

The browser tests are in `e2e/`, at the root of the repository. They run against the Go server with this release inside.

## Layout

```
lib/
  main.dart, app.dart
  core/        api, session, live, query, form, routing, household, format, device, reminders, l10n. No screens.
  design/      tokens, theme and shared widgets, one file for each
  shell/       the frame, the menu, the not-found screen, and helpers that need both core/ and design/
  features/<area>/   auth, tasks, things, house, components_sheet
test/          the same folders as lib/, plus tool/
tool/          Dart scripts
```

- **Imports.** `test/imports_test.dart` enforces these rules. It holds each exception with its reason: add one only when there is no other way, and delete it when it is not needed any more.
  - `design/` imports nothing from the other folders.
  - `core/` imports nothing from `design/`, `shell/` or `features/`.
  - `shell/` imports nothing from `features/`, and a feature imports nothing from another feature.
  - Outside `design/`, import `design/design.dart` and no other file of it.
  - Nothing in these folders imports a file directly in `lib/`, such as `main.dart`.
- Import Material from `package:material_ui/material_ui.dart`. `package:flutter/material.dart` is deprecated, and its classes are different types with the same names.
- The analyser is strict (`analysis_options.yaml`). Lines are 120 characters long.
- Every dependency has a version range. Generated files (`gen/`, `*.g.dart`, `*.freezed.dart`) are committed and never edited. `mise run check-generated` fails when one is stale, or when its source or its `part` line is gone, and names it. Run it while nobody else generates or edits in the same working tree: a half-written source, or a second generation, makes it fail once.

## The API client

`lib/core/api/gen/` is made from `api/openapi.yaml` by `swagger_parser` (`swagger_parser.yaml`). Import `core/api/gen/homeganizr_api.dart` for the types and `core/api/api.dart` for the client:

```dart
final now = await ref.watch(apiProvider).now.getNow();
```

- **The session** is a cookie. In a browser it is HttpOnly: the browser keeps and sends it, and Dart code never sees it. On a phone, `ServerRecord` (`core/server/server_record.dart`) keeps it in the Keychain or the Keystore, and `SessionAdapter` gives it to a request that goes to the member's own server, and to no other. Do not store it anywhere else, and do not read it in a feature. The cookie of the second step of signing in stays in memory only, and goes when the server changes or a session starts.
- **The server** is `serverOriginProvider`: the page's own origin in a browser, the address that the member gave on a phone. Watch it, and write no address of your own.
- **Bytes**, such as a picture, come from `fetchBytes(dio, path)`, which carries the session. Do not open a client of your own: it would lack the session and the limits, and could follow a redirect with it.
- **Limits on a phone** are in `SessionAdapter`, for every request: 15 seconds to connect, 60 seconds without a new part of the answer (200 while a picture goes up), and 20 MB for an answer. A frame of the live connection holds 1 MB. A browser has limits of its own.
- **Language.** Each request names `currentLanguageProvider` in `Accept-Language`.
- **The version of the app** goes in the header `Homeganizr-App-Version` of each request, and in the address of the live connection, because a browser can set no header there. `appVersionProvider` (`core/server/app_version.dart`) holds it: on a phone the version of the installed app, in a browser the release that the build was made from. Do not import `package_info_plus` in code for the browser: there it reads a file of the server, so an old page would give the version of the new one. A build that is no release has no version, says nothing, and is never refused. See [An app that is too old](#an-app-that-is-too-old).
- **No secrets in a text.** The generated types have no `toString` of their own (`build.yaml`), because a request can hold a password. Path parameters are encoded by the client: give them as they are.
- **Failures** are a `RequestFailure` (`server_message.dart`): `ServerMessage` for a refusal, with `text` already in the person's language, `status`, `code` and `field`; `UnexpectedAnswer` for an answer without the contract's error shape; `NoAnswer` for a lost connection. None of them holds a body. Do not log a request or an answer.
- **Unknown values.** An enum of the contract is a sealed class. A value that this build does not know is an `…Unknown`, so a `switch` needs a case for it. Compare with the constants: `member.language == Language.fr`.
- **Unknown fields** are ignored in every answer and every live message, also in a shape that the contract closes with `additionalProperties: false`. `swagger_parser` has no setting for this and writes code that refuses them, so `tool/tolerant_client.dart` changes that in its output, as a step of `mise run app:generate`. What the app sends stays the same.
- **Dates** (`2026-12-05`) are strings. They are calendar days: a `DateTime` in the device's time zone could show the day before.
- **Absent and null.** A field left out of a request object is not sent.
- **Clashes.** The contract has a `TimeOfDay`, as Material has: use `hide` or a prefix. The contract's `Error` is `Error2`; `ServerMessage` replaces it in the app.
- **Live messages** go through `readLiveMessage` (`live_message.dart`). It gives null for a broken frame and `WSMessageUnknown` for a type that this build does not know. Ignore both.

## Texts

The catalogues `l10n/en.json`, `fr.json` and `es.json` are the source. They have the i18next format; English comes first. `tool/l10n.dart` turns them into ARB files, and `flutter gen-l10n` turns those into Dart, all in `lib/core/l10n/gen/`. `l10n/GLOSSARY.md` holds the terms chosen in each language, for the app and the server.

`screens.now.title` is `context.l10n.screensNowTitle`: join the parts of the key, and start each part after the first with a capital. An underscore counts as a separator too. Values are named arguments: `context.l10n.appTitleWithPage(page: page)`. All are strings except `count`, so write a number or a date in the person's language first.

**To add a text:**

1. Look for a key that says the same in `l10n/en.json`.
2. If there is none, add one to the three files, under the part of the app that shows it.
3. Run `mise run app:generate`.

`app:generate` stops and lists every problem: a key that a language lacks (with its English text) or has too much, an empty text, a plural form that a language lacks or does not use, variables or tags that differ from English, and i18next syntax that the script cannot convert. Plurals use i18next's endings: `_one` and `_other`, and `_many` too in French and Spanish. Each form of a plural needs every variable. Only `count` may be left out, and only in `zero`, `one` and `two`.

`test/core/l10n/catalogues_test.dart` fails for the same problems, and also for a text that no code uses, for a letter that Bungee or Silkscreen lacks, and for words written in a widget instead of a catalogue. It sees such words only where they are written straight into a text widget or an argument such as `label:`. The component sheet is not checked: it is in English only.

A text with tags, such as `Signed in as <b>{{name}}</b>`, goes through `richText` (`core/l10n/rich_text.dart`), which gives each tag its style or its link. Never show such a text in a plain `Text`: it holds invisible marks. `plainText` takes them out, for a place that takes no spans.

## Fonts

| Family | Weights | Use |
|---|---|---|
| `Bungee` | 400 | Headings and the labels of keys (`ArcadeFonts.display`) |
| `Atkinson Hyperlegible` | 400, 700 | Everything that is read (`ArcadeFonts.body`) |
| `Silkscreen` | 400, 700 | Small labels (`ArcadeFonts.pixel`) |
| `Atkinson Hyperlegible Ext` | 400, 700 | Fallback only: the letters outside basic Latin |

- Flutter does not join two files into one family. Every text style names the `Ext` family in `fontFamilyFallback`.
- The files in `assets/fonts/` are the source: they are committed, and no script makes them. They are the `latin` and `latin-ext` files of the npm packages `@fontsource/bungee`, `@fontsource/silkscreen` and `@fontsource/atkinson-hyperlegible`, version 5.3.1, unpacked from WOFF to TrueType with the glyphs unchanged. To take a new version, unpack its files in the same way, with any WOFF tool, under the same names, and copy the licence too.
- The family `Roboto` in `pubspec.yaml` is Atkinson Hyperlegible under another name. Without a family of that name, the web engine downloads Roboto from Google at start-up. The engine asks for the file twice, once for each name. A server that sends an `ETag` answers the second time with "not modified", so the file is downloaded once.
- Flutter on the web cannot use the computer's fonts. For a character that no family has, the engine loads a font from `web/fallback_fonts/`: emoji, symbols, Greek and Cyrillic. Other scripts show as boxes. After a change of Flutter version, run `dart run tool/fallback_fonts.dart` in `app/`; a test fails until you do.
- The Material icon font is not in the app, so `Icons.…` draws nothing.
- The font licences are on the licence page (`core/licences.dart`).

Nothing loads from another host at run time. Keep `--no-web-resources-cdn` on every web build and run.

## Web

- Addresses are paths (`/now`), not fragments. A server must answer an unknown path with `index.html`, and a missing file with 404. An `index.html` in the place of a missing font makes the engine report a broken font.
- The semantics tree is on from the start (`main.dart`). Screen readers and the browser tests read it; the page itself is a canvas.
- The renderer is CanvasKit, Flutter's default. The other one, skwasm, needs a second compiled copy of the app, because CanvasKit must stay for browsers without WebAssembly garbage collection. To draw in a separate thread it also needs two more response headers from the server. Look at it again if a screen is measured to be slow.
- `tool/web_origin.dart` puts the app and the API on one origin in development. It listens on loopback only, forwards to one fixed server, and passes `Origin` and `Host` on unchanged, so the server's check of them works as in production. Flutter's own proxy cannot forward a WebSocket.

## Phones and tablets

One code base serves iPhone, iPad, and Android phones and tablets. The identifier is `com.usehomeganizr.app` on both systems.

### What a computer needs

- iOS: a Mac with Xcode. The native packages come through Swift Package Manager, so CocoaPods is not needed.
- Android: the Android SDK, with its license accepted, and Java. Android Studio brings them all.

Each phone task runs `tool/phones.dart` first. It says what is missing, and installs nothing. Gradle downloads a missing part of the Android SDK by itself once the license is accepted.

CI builds the debug APK. No job builds for iOS, so run `app:ios` after a change in `ios/` or of a native package.

### Sign a build for your own phone

- **iPhone or iPad**: run `mise run app:setup`, open `ios/Runner.xcworkspace` in Xcode, choose the target Runner, then your own team in "Signing & Capabilities". If Apple says that the identifier is taken, write one of your own. Choose your device and the Release configuration, and run. Xcode writes the team and the identifier into the project file: do not commit them.
- **Android**: make a key with `keytool`, which is part of Java. Write `android/key.properties` with `storeFile` (absolute, or relative to `android/`), `storePassword`, `keyAlias` and `keyPassword`, then run `mise run app:android:release`. Git ignores the file and the keystore. Without the file, the release has the debug key of the computer, and the build says so. Keep the key: Android takes an update only when it has the same one.

### TestFlight

This sends the iOS app to your own Apple account. You need a Mac with Xcode and a paid membership of the Apple Developer Program. The setup is in `ios/fastlane/Fastfile`; Ruby and fastlane come from `ios/mise.toml`, apart from the root file, so that only a person who ships installs them.

Once, by hand:

1. In the Apple developer portal, under "Certificates, Identifiers & Profiles", register the identifier of the app. It is `com.usehomeganizr.app`, or your own if Apple says that this one is taken (see below).
2. In App Store Connect, add an app with that identifier.
3. In App Store Connect, under "Users and Access", "Integrations", make an API key with the **Admin** role, which lets Xcode sign with Apple's cloud-managed certificate. Download the `.p8` file: Apple offers it once. Keep it outside the repository.
4. Give the four values below. A file `mise.local.toml` at the root of the repository holds them, and git ignores it:

   ```toml
   [env]
   ASC_KEY_ID = "the id of the key"
   ASC_ISSUER_ID = "the issuer id, on the page of the keys"
   ASC_KEY_PATH = "~/path/to/the/key.p8"
   APPLE_TEAM_ID = "the team id, under Membership details in the developer portal"
   ```

Give `ASC_KEY_PATH` as an absolute path, or one that starts with `~`: a relative path is read from inside `ios/`. Then run `mise run app:ios:testflight`. The first run installs Ruby and fastlane. If `mise` says that a file is not trusted, run `mise trust` with its path.

- No certificate or profile is made or kept on the Mac. Xcode signs the export with the key.
- The version name is the latest `v*` tag that the checked-out commit contains, without the `v`: tag `v1.2.3` gives `1.2.3`. `HOMEGANIZR_APP_VERSION` replaces it. With no tag and no variable, it is the name in `pubspec.yaml`. Apple takes only three numbers, `MAJOR.MINOR.PATCH`, so any other shape stops the build.
- The build number is the date and time of the build in UTC, as `YYMMDDHHMM`. It does not come from `pubspec.yaml`.
- The app sends `git describe` to its server as its release, as the web build does; `HOMEGANIZR_VERSION` replaces it.
- No server address goes into the build: each member types it in the app.
- **Your own identifier**: set `HOMEGANIZR_IOS_BUNDLE_ID`, in the same file. No tracked file changes.
- **Encryption**: `Info.plist` says `ITSAppUsesNonExemptEncryption` is false, so App Store Connect does not ask at each upload. The app uses HTTPS, through Dart's own TLS and not Apple's, and the Keychain. Apple asks for no document for this, except to sell the app on the App Store in France: before that, file the French encryption declaration, or leave France out. If your case differs, change the key: the statement is yours.

### The server

- The address of a server is `https`, and the phone must trust its certificate. A public certificate authority is the simple way. An iPhone also takes your own authority, when you install it and turn on full trust for it in Settings. An Android phone does not: Dart reads only the authorities that come with the system, not the ones that a person adds.
- There are no universal links or app links. Each household has its own domain, and these links need the domain in the app at build time. A link in an email opens the web app.

- The first screen of a phone asks for the address (`features/auth/server/`, `/server`). Until there is one, the router leads every address there. "Change the server" on the sign-in screen opens it again. Before the app moves to another address, it tries to sign out of the server before, for 3 seconds at most. Then it forgets that server's cookies, whatever came of the sign-out. Leaving the screen during that wait gives the change up.
- Nothing typed for one server goes to another. A change of server ends the session, also for a request that waits: see "A write that starts after an `await`". `Session.enter` checks it for the requests that start a session. A provider that keeps something typed watches `serverOriginProvider`, as `typedEmailProvider` does.

### Back

Every address stands alone: the router keeps no history. So each inner screen says where back leads, with `onBack` of `ShellPage` or `AuthLayout`: the same place as its Back or Cancel key.

- Android's key and gesture, and a swipe from the left edge on iOS, all do this (`shell/system_back.dart`). A dialog closes first, and an open `ArcadeSelect` before it. Something else that opens without a route adds itself to `OpenLists`.
- Without `onBack`, Android leaves the app and iOS does nothing. That is for the main screens.

### Away and back again

`liveUpdatesProvider` does this for the whole app. While a phone app is out of sight, it can lose its connection and its timers. When it returns, the live connection is tested, what may have changed is read again, and the household's day is looked at again. A screen does nothing for it. `watchWindowProvider` tells when the app goes out of sight.

### Turning and large text

- A turned tablet goes from one layout to the other. A field keeps its text only when its widget keeps its key in both: `ShellPage` and `AuthLayout` do it for their page. A screen that builds two trees gives its parts a `GlobalKey` (`place_board.dart`).
- Texts grow with the text size of the phone. Only the logo, a large heading, the letter of a member and the icon keys have a limit, each with its reason. `test/shell/large_text_test.dart` opens the main screens with the largest size.

### The camera and files

- `scanCameraProvider` (`features/things/scan/`) makes the camera of the scan screen, and is null in a browser. A test replaces it.
- Some packages leave a private file behind: a photo, a shared label. `deleteLeftFiles()` deletes them at the start. When you add a package that writes files, add the pattern of their names to `features/things/left_files_other.dart`.

### Notifications

The app plans the notifications on the device itself (`core/reminders/`). The server sends none, and there is no push service. `reminderDeviceProvider` is null in a browser: nothing is read for notifications there, and the Me screen shows no setting. A test puts a `FakeDevice` in its place (`test/core/reminders/support.dart`).

```mermaid
flowchart LR
  choices["The member's choices<br/>(reminder_choices.dart)"] --> plan
  reads["Now, Upcoming, the two lists<br/>(reminder_reads.dart)"] --> plan["planReminders<br/>(reminder_plan.dart)"]
  plan --> schedule["ReminderSchedule<br/>(reminder_schedule.dart)"]
  schedule --> system["iOS or Android<br/>(reminders_other.dart)"]
```

- **When.** `remindersProvider` plans again after each fresh read and each change of a choice, the language or the time format. It reads only what the switches need. `BackgroundRefresh` does the same in an isolate of its own while the app is away. It asks the system for a turn every 4 hours at most. Android gives it when the phone has a network. iOS decides alone, and gives none to an app that the member closed by hand. The Simulator never runs it. It stops reading 7 days after the app was last in front: each read counts as a use of the session, and a forgotten phone must not stay signed in for it.
- **How far.** `planReminders` plans today and the 6 days after it. iOS keeps 64 waiting notifications for an app, so `ReminderSchedule` keeps the 60 nearest.
- **What.** A plan names only what is still to do on a day that has not passed. Put no late, missed or overdue task in it, and no count of them. What was sent once is not sent again on that day, also when its time moves. After a restart of an Android phone, `RemindersBootReceiver` drops what has passed meanwhile before the package plans the rest again. It keeps the one about things, which is said only once.
- **Things to look at** comes once, on the first day at the member's hour when "Running low" or "Expiring soon" holds an item that the device has not spoken of. A plan only says what the lists hold (`FoundThings`). `ReminderSchedule` compares that with its note on the disk (`ReminderNote`), and forgets an item that has left a list: it is new when it comes back. Each list counts on its own, so an item that expires soon and then runs low is new too. The app and the refresh in the background share only that note, so what was read before the last read in the note is left out. A device that may not notify has spoken of nothing.
- **The end of a session** takes back everything that waits or is shown. "Sign out", another member and another server also delete the choices and the whole note. After a session that ended by itself, the choices and the items already spoken of wait for the same member. A refresh in the background may be running at that moment, so it looks at the stored choices before and after it plans, and takes its plan back. Never stop it from the app: it could not look again.
- **The time** is a moment of the household's time zone (`HouseholdClock.momentOf`). Android can deliver some minutes later, because the app does not ask for exact alarms.
- The name `com.usehomeganizr.app.reminders` of the refresh is in `reminders_other.dart`, `AppDelegate.swift` and `Info.plist`.

### Permissions and private data

- The system asks the member to allow notifications when they turn on the first switch, and never at the start. Android also gives the app four permissions without a question: to start after a restart of the phone, to vibrate, to stay awake for the refresh, and to see whether there is a network. iOS lets it refresh in the background (`fetch`). There is no push entitlement.
- The device keeps the choices, the id of the member and the address of the server in the app's preferences, the times of what was sent, and the ids of the items it has spoken of. No title and no name goes there. The texts of the notifications that wait are with iOS itself, and on Android in private preferences of the package, until they are sent or taken back. On Android they are private on the lock screen; an iPhone follows its own setting "Show Previews".
- The app asks for the camera, and on iOS also for the photos and the local network, where a household's server often is. iOS shows the reasons in `ios/Runner/<language>.lproj/InfoPlist.strings`. `Info.plist` holds the English ones again.
- The `camera` package adds the microphone and the storage to Android. `AndroidManifest.xml` takes them out, and iOS has no reason text for the microphone, so always open a camera with `enableAudio: false`.
- The session lives in the Keychain and in the Android Keystore. Android puts nothing of the app in a backup or on another device (`res/xml/`). A backup of an iPhone holds the preferences, with no secret in them, and no other device can read the item of the Keychain.
- **The app switcher** shows the launch screen in place of the app on iOS (`SceneDelegate.swift`). Android keeps no picture of a screen while a secret can be read on it: a widget that shows one has a `SecretOnScreen` (`design/base/secret_on_screen.dart`), as `PasswordField` does. `openAuthenticator`, in the same file, gives the key of two-step sign-in to an app of the phone. Before Android 13 this also stops a screenshot of that screen. Copy a secret with `copySecret`: it stays off the preview of the clipboard and off other devices.
- `test/tool/phone_projects_test.dart` checks all this in the project files. A native package can add a permission by itself. The CI job `app-android` compares the merged manifest with a list (`.github/scripts/android-permissions.mjs`).

### Icon and launch screen

`mise run app:icons` (`tool/icons.dart`) makes every image from the SVG files in `assets/` of the repository. Run it after a change of one of them: `test/tool/icons_test.dart` fails when an image does not match its source.

| File in `assets/` | What it is for |
|---|---|
| `icon.svg` | The app icon: iOS, the icon of Android 7, the web manifest and the Apple touch icon. The sky of Android's adaptive icon has its colours |
| `icon-foreground.svg` | The sun alone, with the stripes and the house cut out: the dark look of iOS, the front layer of Android's adaptive icon, and the launch screens |
| `icon-tinted.svg` | The same in grey: the tinted look of iOS and Android's themed icon |
| `icon-favicon.svg` | The icon drawn for the 16 pixels of a browser tab |
| `icon-alternative-key.svg` | An alternative icon, a magenta key with a house. It is not used yet |

The launch screens show the sun on the colour of the page. Android 12 and later draw their own launch screen, from `res/values-v31/`.

## The component sheet

`/components` shows every shared widget. A debug run has it. A release has it only with `--dart-define=COMPONENT_SHEET=true`, and then opens on it, without a server and without sign-in. `core/build_flags.dart` holds the flag.

## Design system

`lib/design/` holds the look of the app: import `design/design.dart` and nothing else from it. To see the widgets, open the component sheet. The widgets hold no words, no data and no route: they get each text from the screen.

### Tokens

- `tokens.dart` is the source of every colour, size and text style. It has two levels of colour: `ArcadePalette` holds the raw colours, and `ArcadeColors` holds the roles. A widget reads a role: `context.colors.stateLit`.
- A raw colour or a colour of the palette in any other file fails `test/design/raw_colours_test.dart`. A role that is no colour of the palette fails `test/design/tokens_test.dart`.
- Sizes are constants: `ArcadeSpace.s3`, `ArcadeDepth.md`, `ArcadeRadius.sm`, `ArcadeMotion.press`, `ArcadeBreakpoints.wide`. Ask `context.isWide` (640px) and `context.isComputer` (1000px) for the layout.
- Text styles come from `context.type` (`body`, `small`, `h2`, `label`, …). Each has the fallback fonts. Show a text with `ArcadeText`, not `Text`: it takes exactly the height of the design's lines.
- `context.reducedMotion` is true when the person asked for less motion. A movement then happens at once; a running bar is not shown.

### Widgets

| File in `design/widgets/` | Widgets |
|---|---|
| `button.dart` | `ArcadeButton`, and `ArcadeButton.link` for a link that looks like a key. `square: true` is for one sign, as the keys beside a quantity. `snug: true`, on a link, leaves less room beside the words, for keys that share a narrow line |
| `text_input.dart`, `select.dart`, `time_zone.dart` | `ArcadeTextInput`, `ArcadeSelect`, `TimeZoneRow`, `TimeZonePicker` |
| `password_field.dart`, `language_keys.dart` | `PasswordField`: a password with its Show key. A phone's keyboard learns nothing of it, also while it shows. `LanguageKeys`: the three languages, each named in itself |
| `text_link.dart` | `TextLink`: a link in the words of the page. `TextLink.span` is one inside a sentence, for `ArcadeText.rich` and `Note.rich` |
| `number_field.dart`, `date_field.dart`, `time_field.dart` | `ArcadeNumberField`, `ArcadeDateField`, `ArcadeTimeField` |
| `form_keys.dart`, `keep_clear.dart` | `FormKeys`: the keys at the end of a form. `equal: true` gives them the same width on a phone. `KeepClear` scrolls a control clear of them; `ShellPage` puts it there |
| `checkbox.dart`, `toggle.dart` | `ArcadeCheckbox`, `ArcadeToggle` |
| `segmented_control.dart`, `option_cards.dart` | `SegmentedControl` (and `.multiple`), `OptionCards` |
| `sortable_list.dart` | `SortableList`: rows that the member drags by their `HandleKey`, or moves with its keys. `keyOrder` and `dropOrder` give the new order |
| `task_card.dart`, `undo_row.dart`, `list_row.dart` | `TaskCard`, `UndoRow`, `RowList` around the rows of a list, `ArcadeRow` with `MemberMark`, `Tag` and `HandleKey` |
| `chip.dart`, `time_plate.dart`, `schedule_plain.dart` | `ArcadeChip`, `TimePlate`, `SchedulePlain` |
| `type.dart`, `section_header.dart`, `page_head.dart`, `panel.dart`, `page_section.dart` | `Heading`, `SmallLabel`, `Logo`, `SectionHeader`, `PageHead`, `Panel`. `PageSection`: a part of a screen as a region, which draws nothing |
| `note.dart`, `loading.dart`, `empty_state.dart` | `Note` (`Note.rich` for a link in its words; `compact: true` for a low aside), `NoteRegion`, `NewVersionNote`, `LoadingLine`, `EmptyState` |
| `dialog.dart` | `showConfirmation`, `showArcadeDialog`, `ArcadeDialog` |
| `page_scroll.dart` | `PageScroll`: the scrolling page of a screen, in a `Scaffold`. `ShellPage` has it |
| `qr_code.dart` | `QrCodeView`: an address as a QR code, on its own light ground. `QrSquares` gives its squares alone, for the PDF of a label |
| `synthwave_floor.dart` | `SynthwaveFloor`: the magenta floor at the foot of the rail and of the sign-in screen |
| `nav_key.dart`, `page_grid.dart` | `NavKey`, and `PageGrid`: the surface of a page, whose text can be selected (`PageScroll` has it) |

### Behaviour

- `base/pressable.dart` is the behaviour of everything that can be pressed: pointer, Space, Enter, hover, focus ring, busy. Do not use `InkWell`, `GestureDetector` or a Material button for a control.
- **Disabled and busy differ.** `onPressed: null` is disabled and takes no focus. `busy: true` is a request on its way: the control keeps the focus and does nothing.
- **One press, one request.** Two presses can come before the next frame, when nothing shows busy yet. Send through `OnceGuard` (`once_guard.dart`), and give its `busy` to the control. Dialogs do this by themselves: the second press on the key that opens one opens nothing, and `showConfirmation` sends once.
- `PageScroll` holds the focus while no control has it. So Page Down, Space, Home and End scroll from the start, a tap beside a field closes a phone's keyboard, and the page takes the focus of a control that goes away.
- A note that comes and goes stands in a `NoteRegion` that is always there, so that a screen reader hears it. Empty, it takes no height and no width. Its `gap` is the room above the note (6px under a field): do not put the region in a column with a `spacing`, which counts while it is empty too.
- `ArcadeTextInput.error` draws its note under the field. When one note above the form says it for all the fields, use `invalidBecause`: a screen reader still hears the reason with the field. `PasswordField`, `ArcadeSelect` and `TimeZonePicker` have it too.
- `ArcadeSelect` takes an optional `search` (`SelectSearch`): a field at the top of its list that filters the options as the member types. `TimeZonePicker` has it.
- A row of keys that scrolls sideways stands in a `MouseScroll` (`base/mouse_scroll.dart`), so that the wheel and the drag of a mouse move it too. `SegmentedControl` does this on its one-line rows.
- **Text fields.** A screen reader hears a field that is `busy` or `readOnly` as read-only, and the text of a field is always in the page.
  - `readOnly: true` is for a value to copy. The first click selects all of it.
  - A field that the app focuses keeps its caret. The Tab key selects its text, as in a browser.
  - A field with the search sign as its `prefix` has a sign that empties it, once it has text. It keeps the focus in the field.
  - `base/browser_text_web.dart` does this in the browser's own fields. It also keeps the browser's focus in the field that has the app's, when Flutter's web engine would take it away. Read its comment before a change of Flutter version.
- **Number, date and time fields** take a `value` and an `onChanged`. The sign that opens the calendar or the clock is inside the field, at its right end. The fields correct nothing that is typed: the screen refuses it in its own words.
  - `ArcadeNumberField` hands out the text. Read it with `wholeNumber(text, min: 1, max: 999)`, which gives null for an empty or bad number. `unitText` or `unit` (a select) stands beside it.
  - `ArcadeDateField` (`2026-12-05`) and `ArcadeTimeField` (`20:00`) hand out null while the field is empty and while the text is no date or time yet. `onUnreadable` tells the two apart: an optional date needs it, or "31/02/2026" is saved as no date.
  - Their words come from `dateWords(context, format)` and `timeWords(context, format)` in `shell/shell.dart`, with `ref.watch(formatProvider)`. `clearable: true` adds a key that empties the field to the dialog; `today` marks the household's day.
- `FocusTarget` (`base/focus_target.dart`) is for a text that the app moves the focus to. It is no stop for the Tab key.
- A symbol is a shape in `icons.dart`, not a letter: a letter that no font has shows as an empty box.
- `announce('…')` says a sentence to a screen reader for a change that no note shows. `alert: true` interrupts. The same sentence asked for twice is said twice.
- `base/web_press_web.dart` works round Flutter's web engine, which holds back a press for up to 200 ms while the semantics tree is on. Read its comment before a change of Flutter version, and try a quick click on the sheet after it. It also keeps the focus on a control whose row moves up a list: try a held arrow key on the handle of a place too.

### Names for tests

Each control needs an `id`. The widget puts its kind before it, and the browser gets the whole as the attribute `flt-semantics-identifier`. An `id` is in English, does not change with the language, and is used once on a screen.

| Name | What it is |
|---|---|
| `button.save`, `link.house` | A button, a link |
| `field.email` | A text field. Its error is in `note.field.email`. A search field has `button.<id>.clear` |
| `checkbox.paused`, `toggle.agents` | A checkbox, a toggle |
| `button.due.pick`, `dialog.due.pick`, `day.due.2026-12-05` | The sign inside the date field `due`, its calendar, and a day. The keys of the dialog are `button.due.cancel`, `.clear`, `.today`, `.previous` and `.next` |
| `button.at.pick`, `select.at.hour`, `select.at.minute`, `button.at.set` | The sign inside the time field `at`, and its dialog |
| `select.room`, `select.room.list`, `select.room.garage` | A select, its open list, an option (by its value) |
| `choice.kind`, `choice.kind.one` | A segmented control or option cards, and an option |
| `row.<id>`, `checkbox.done.<id>`, `link.task.<id>`, `button.discard.<id>`, `button.undo.<id>` | A task row and its controls |
| `link.<row id>`, `handle.<id>` | The name of another row, and the handle that moves it |
| `link.nav.now`, `link.nav.things` | A key of the menu |
| `link.me` | The key with the member's initial, which opens Me |
| `link.skip`, `link.logo`, `link.add-task`, `button.sign-out` | The other controls of the frame |
| `dialog.picker`, `field.picker.find`, `button.picker.path.<id>`, `button.picker.place.<id>`, `button.picker.cancel`, `button.picker.confirm`, `note.picker` | The place choice: its search, the keys of its path and of its places, its two keys and its note |
| `button.places.choose`, `row.task-place.<id>`, `button.task-place.remove.<id>`, `note.places.full` | The places of a task in the editor: the key that opens the choice, the row and the "Remove" key of each one, and the note at the limit |
| `row.step.<id>`, `field.step.<id>`, `checkbox.step.<id>`, `button.step.remove.<id>`, `handle.<id>`, `field.step.new`, `button.steps.add`, `note.steps.full`, `note.steps.tick` | The steps of a task in the editor: the row, the words, the tick box, the "Remove" key and the handle of each one (`added.0` is the id of the first one that is not saved yet), the line that adds one and its key, the note at the limit, and the note about a tick that was not saved |
| `button.items.choose`, `link.item.<id>`, `button.item.remove.<id>`, `note.items.full` | The items of a task in the editor: the key that opens the choice, the link and the "Remove" key of each one, and the note at the limit |
| `button.picker.item.<id>`, `button.picker.more` | The item choice: an item, and "Show more". Its other names are those of the place choice |
| `field.code`, `button.code.kind`, `button.second-step`, `link.back`, `note.second-step` | The second step of signing in: the code, the key that changes its kind, "Sign in", "Back" and the note |
| `section.two-step`, `button.two-step.<what>`, `field.two-step.<what>`, `image.two-step`, `section.two-step-codes`, `text.two-step.code.1` to `.10` | Two-step sign-in on Me: its keys (`on`, `confirm`, `cancel`, `copy`, `open`, `new-codes`, `turn-off`, `codes.done`), its fields (`password`, `key`, `code`), the QR code, and the recovery codes |
| `button.member.two-step.<id>`, `dialog.member.two-step` | The owner's key that turns it off for a member, and its dialog |
| `dialog.delete`, `button.delete.keep`, `button.delete.confirm` | A confirmation and its keys |
| `section.<id>` | A part of a screen, under its own heading |
| `toggle.reminders.tasks`, `.daily` and `.things`, `select.reminders.hour`, `choice.reminders.whose`, `note.reminders` | The notifications on the Me screen of a phone: the three switches, the hour, whose tasks, and the note when the system does not allow them |
| `note.demo`, `note.demo.<what>`, `button.demo-fill` | On a demo: the line on every screen, the note in the place of what a public demo refuses (`note.demo.password`), and the key that fills in the sign-in |
| `note.server-too-old.<what>` | The note in the place of what the server is too old for (`two-step`, `connect`, `connections`, `delete-account`, `token.setup`) |
| `heading.<id>` (`heading.page` is the title of the screen), `note.<id>`, `loading.<id>` | A heading, the place of a note, a loading line |

In Playwright: `page.locator('[flt-semantics-identifier="button.save"]')`. In a widget test: `find.bySemanticsIdentifier('button.save')`.

### Add a widget

1. Make one file in `design/widgets/` and export it from `design.dart`. Draw boxes with `Face` (`base/face.dart`): it draws the slab, the bevel, the glow, the dashed edge and the focus ring, and it animates them.
2. Wrap what can be pressed in `Pressable`. Give it an identifier, a label and a role.
3. Let it grow: no fixed height around a text. Add it with long French words to `test/design/wrapping_test.dart`, which tries it from 260px and with text twice as large.
4. Show it on the component sheet, in each of its states (`features/components_sheet/`).
5. Write its test in `test/design/widgets/`. `test/design/support.dart` has the helpers.

## Shell

`lib/shell/` is the frame around the screens of a member. Import `shell/shell.dart`. From 1000px the menu is a rail on the left. Below, a bar with the logo, House and the member's key to Me scrolls away with the page, and the menu is a bar at the bottom.

**A screen behind the gate** returns one `ShellPage`. Its content starts with a `ShellHead`:

```dart
ShellPage(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ShellHead(context.l10n.screensNowTitle, eyebrow: '…', sub: context.l10n.screensNowSub),
      …
    ],
  ),
)
```

| Widget | What it does |
|---|---|
| `ShellPage` | The `Scaffold`, the `PageScroll`, the menu, the margins of the page, the skip link, the app-wide notes and the safe areas of a phone. Add none of these yourself. `menuOnPhone: false` is for a form (a task, an item), which has no bottom bar on a phone. |
| `ShellHead` | The title, its small label and its line. On the computer it draws "Add task" too; on a phone only with `addOnPhone: true`, which the screens of tasks set. `showAdd: false` leaves the key out, `action: ShellAction(...)` puts another in its place, `look: HeadingLook.h1` is for the inner screens. |
| `ScreenHeading` | Goes around the first heading of a page that has no `ShellHead`, such as sign-in. |
| `ReadFailedNote`, `NotRead` | Above the content, that a later read failed. In its place, that it is being read or that the read failed, with "Try again". See [How a screen is built](#how-a-screen-is-built). |
| `keyboardStillIn`, `moveKeyboard`, `neighboursOf`, `FocusPlace` (`keep_focus.dart`) | Where the focus goes when its control goes away or an answer comes late. |
| `PasswordAgainField` | The member's password, asked again by a form that opens a way into the household or changes how they sign in, with `passwordAgainProblem` and `passwordRefusal`. Import `shell/password_again.dart`. |
| `AgentSection`, `ListRead` | A part of the panels about agents, and what a list in a panel shows while it is read. Import `shell/agent_section.dart` and `shell/list_read.dart`. |
| `DemoNote`, `DemoBanner` | On a demo server. See [A demo](#a-demo). Import `shell/demo_note.dart`. |
| `ServerTooOldNote` | In the place of what an older server lacks. See [A server that is too old](#a-server-that-is-too-old). Import `shell/server_too_old_note.dart`. |
| `PasswordController`, `FreshPasswordField` | A password that can be emptied for good. Import `shell/password_controller.dart`. |
| `CodeField` | The code of an authenticator app or a recovery code, with `CodeKindKey`, which changes between the two, and `codeProblem`. Import `shell/code_field.dart`. |

**The keys of a form** (Save, Cancel) are one `FormKeys`. Give it to the page, and put the same widget in the content on a computer:

```dart
final keys = FormKeys(main: ArcadeButton(id: 'save', …), others: [ArcadeButton.link(id: 'cancel', …)]);
return ShellPage(
  menuOnPhone: false,
  formKeys: keys,
  child: Column(children: [ShellHead(…), …, if (context.isComputer) keys]),
);
```

Below 1000px the page pins them to the foot of the window, above the on-screen keyboard and the safe area. The page ends above them, so nothing lies behind them. A control that takes the focus, or that was pressed while half hidden, scrolls into view by the smallest move. To bring something else into view, such as a note, call `showOnScreen()` on its render object.

- **Title and focus.** On each change of screen, the title of the document follows the heading, and the focus moves to the heading (`route_change.dart`). A control of the new screen with `autofocus` keeps the focus. A change of filter in the same address moves nothing.
- **A control that goes away** with the focus, or is disabled, leaves it to the heading of the screen. A list that knows a better place, such as the next row, moves it there with `moveKeyboard(node, scope: …)`, which waits for the frame, and does nothing when the person has gone on to a control outside the `scope`. For a move that the person has just asked for, give `scope: FocusManager.instance.rootScope`: it then moves in any case. `neighboursOf(rows, id)` gives the rows to try, in order.
- **A crash.** `CrashBoundary` (`crash.dart`) shows an apology in the place of the app when a widget fails to build. Errors go to `reportError` (`core/report_error.dart`): the kind only, in development only.
- **A screen in the place of the whole app** is a `StopScreen` (`stop_screen.dart`): one card with a heading, words and keys. It needs no router. The apology and `TooOldScreen` use it.
- **The menu** is the list in `places.dart`. Now, Upcoming and All tasks carry the filters `who` and `room` to each other. Every "Add task" key calls `goToNewTask`, also there.
- **The way back.** Every link to the editor of a task calls `openEditor(context, address)` (`way_back.dart`), which tells it the address to return to. The editor reads it with `EditorOrigin.of(state)` and leaves with `returnFromEditor(context, origin)`. It holds after a reload and with the browser's Back, because it is in the `extra` of the route. Put only plain JSON in an `extra`. A redirect drops the `extra`, so the gate writes the way back into the editor's address (`?back=…`) when it leads to sign-in. `EditorOrigin` reads it there too, by the same rule as `from`: an address of this app only.
- **From a task to an item and back.** The editor opens the page of an item with `openItem(context, address)`, also there. That page reads `LeftEditor.of(state)`: it returns to the editor, and the editor still knows its own way back.
- **An app-wide note** has one file in `shell/notes/`, whose region is in every page from the start. `picture_slot.dart` says that a picture was not sent or not removed, wherever the member has gone since. `new_version_slot.dart` speaks when the server's `hello` names another release than the build's own, which comes from `--dart-define=HOMEGANIZR_VERSION=v1.2.0`. Without it the note never shows. Give a note 16px below it, as `sign_out_slot.dart` does.
- **"Sign out"** keys share `signOutProvider`: one request, one note on a failure.
- An address that no route has shows `NotFoundScreen`: in the frame for a member, alone for anybody else.
- In a test, `openApp` (`test/features/support.dart`) opens the whole app at an address, with the frame. `FakeBrowser` (`test/features/browser.dart`) is the browser's history: what an action added to it, and Back.

## How a screen is built

Copy `lib/features/tasks/`: Now is the example. One feature is one folder.

| File | What is in it |
|---|---|
| `now_query.dart` | The read: one class with `Query`, and one line that names the live events it follows. No widget. |
| `now_screen.dart` | `NowScreen`, and private widgets for its parts. No request. |
| `task_row.dart` | `TaskRow` and `RowGroups`: what the server sends for Now and Upcoming, in one shape. |
| `task_row_card.dart` | The widget of one row, for both screens. |
| `task_actions.dart` | The writes about a row, and what they change on both screens before the server has answered. |
| `undo_window.dart` | What one screen does with a row: done, discard, undo, the 6 seconds, the note and what is announced. |
| `row_focus.dart` | Where the focus goes when a row changes or leaves. |
| `schedule_words.dart` | Words that more than one screen shows. Plain Dart, with a plain test. |
| `routes.dart` | The addresses of the feature. |

1. **The query first.** Name every event that can change what the screen shows, also through a name on it: Now shows members and places, so it follows both. Give `dayOf` when the answer depends on today. `keepAlive: true` keeps the last answer for a screen that people come back to.
2. **The screen** watches the query and picks one of these, in this order:

   | The answer has | The screen shows |
   |---|---|
   | `data` | The content |
   | no `data`, and a failure | `NotRead`: the words of the server or your own, and "Try again" |
   | neither | `NotRead`: the loading line |

   `ReadFailedNote` always stands above all three. It says when a later read failed, and the content stays. "Try again" keeps the focus while the query reads.

   Two places differ. The panels of House and Me use `ListRead` (`shell/list_read.dart`): with a list on screen they say nothing of a later failed read. Find takes its results away when a search fails, because old results do not answer a new search.
3. **Only the widget that needs a provider watches it.** The parts get their data through the constructor.
4. **Order and lists come from the server.** Do not sort or count on the screen.
5. **Texts** come from `context.l10n`, dates and times from `formatProvider`. An unknown value of the contract shows nothing, rather than something wrong.
6. **Semantics.** A part with a heading is a `PageSection` with the heading's words as its label. `SectionHeader` makes the heading, `RowList` the list, and each row gets a `ValueKey` with the id of its data.
7. **Navigation** is `context.go(address)`. Give the same address to the widget's `url`, so that the browser has a real link.

**The Who and Room filter** of the lists of tasks is `TaskFilters` (`lib/features/tasks/task_filters.dart`). Its builder gets the filter: `FilterPanel(filters, label: …)` draws the keys, `filters.matches(assignee: …, places: …)` tests a row, and `EmptyByFilter(filters, …)` stands in place of a list that the filter emptied. The address holds the filter: one entry in the history for each choice. All tasks (`all_tasks_screen.dart`) is the example. Call `ref.watch` in the `build` of the screen, never in this builder: it also runs alone, and the screen would then lose and restart its reads.

**A form** is described in the next section. Sign-in (`lib/features/auth/sign_in_screen.dart`) is the short kind. The controllers and a `OnceGuard` live in the state of the screen. One note above the fields says what went wrong, and the focus goes to the field it is about. A password goes from its controller to the request: never into a provider, a log or a store. To empty that controller is not enough while its field stays on the screen, because undo and the browser's own field keep the password: use `PasswordController` with a `FreshPasswordField` around the field (`shell/password_controller.dart`), inside the `PasswordGroup`. The group must outlive the field, and also a form that something else takes the place of (the new token): at the end of a group the browser closes whatever field is being typed in. So put the group around the place, not in the form.

**Browser password managers** see a field only with `autofillHints`, inside an `AutofillGroup`: a `PasswordGroup` when there is a password in it, because Flutter's own group does not tell the keyboard of a phone to learn nothing. Call `TextInput.finishAutofillContext()` when the password was right, not before: it makes the browser offer to keep it. `BrowserField` keeps the browser's fields and the controllers equal. Call `readBrowserFields()` first in the submit of a form with a password.

**A signed-out screen** is built from blocks of `features/auth/`:

- `AuthLayout` is the page: the stage, the panel, the heading and the skip link. Put the rooms of `AuthGaps` between its children. When the screen changes at the same address (the form, then "Check your inbox"), give it a new `id`: the heading takes the focus again. The heading also takes it when the app opens on the screen. Only sign-in says `focusOnOpen: false`.
- `FormNote`, in a `FormNoteRegion`, takes the place of `FormProblem`: one note above the fields, also for a problem of one field. The setup screen is different: each note stands at its field, all that apply show together, and only a failure that belongs to no field shows above the form. A signed-out screen changes language in place: our words must follow, and the server's words must go. `FormProblem` keeps plain words, so it cannot do this. Move the focus with the same two functions as a form: `focusAtEnter` and `focusWhenAnswered` (`core/form/form_problem.dart`).
- A request that starts a session goes through `Session.enter`, not through `write`: its answer changes the session, and `write` would drop it. It throws a `RequestFailure`. Show the server's words only when `isExpectedRefusal`.
- A right password of a member with two-step sign-in throws a `SecondStepNeeded`. Show `SecondStepScreen` (`second_step_screen.dart`) with its `proof`. Keep the proof in the state of the screen only: it is a secret, and it ends with the step. `Session.completeSignIn` sends it with the code.
- `typedEmailProvider` carries the email typed at sign-in to `/forgot-password`, in memory only.

## How a write and a form are built

The helpers are in `core/query/` and `core/form/`. The examples are parts of `test/core/query/write_example.dart`, which is compiled and tested: copy from there. In a feature, the words come from `context.l10n`.

### A write

`features/<area>/<thing>_writes.dart` holds one small class, with one method for each write, named by its verb. File and class are singular: `MemberWrites` in `member_writes.dart`. Its provider is `@Riverpod(keepAlive: true)`: a form keeps the object over an `await` and uses it again, and a provider that has gone would give it a dead `ref`.

```dart
class PlaceWrites {
  PlaceWrites(this._ref);
  final Ref _ref;

  Future<Outcome<Place>> move(String id, String parentId) => write(
    _ref,
    (api) => api.places.movePlace(placeId: id, body: MovePlaceRequest(parentId: parentId)),
    after: (_) => _reread(),
  );

  Future<Outcome<void>> delete(String id) =>
      writeDelete(_ref, (api) => api.places.deletePlace(placeId: id), after: _reread);

  void _reread() => _ref.read(householdPlacesProvider.notifier).reread();
}
```

| Outcome | What the screen does |
|---|---|
| `Done(data)` | Goes on |
| `Refused(words, code, field, status)` | Shows `words`, or its own general line when they are null |
| `Dropped()` | Nothing: the session changed |

- `write` never throws for what the server or the connection does, and it reports what nobody expected. `writeDelete` counts a 404 as done.
- `after` brings the queries up to date, also after a refusal (its data is then null): `put(data)` when the answer holds the query's new content, `reread()` otherwise. To reread two lists whatever the outcome, reread both in it. When several lists follow the same event, `ref.read(queryHubProvider).event(LiveEvent.items)` rereads them all. Do not wait for the live event of this window's own write. Do not reread the query of the thing that you deleted: its answer is a 404.
- **A write that can be given up** (a picture) hands its own `CancelToken` to the request. Cancelled, it is `Refused` without words, and it is not reported as a fault.
- **A write that starts after an `await`** checks the session marked at the press: `final sameSession = ref.read(sessionEpochProvider).mark();`, then `if (!sameSession()) return;` before the write.
- **Busy** is an `OnceGuard` in the state of the widget that has the key. Only when a write must stay busy after its screen is left, keep the busy ids in a `keepAlive` provider that watches the session's epoch, as `shell/sign_out.dart` does.
- **A refusal** shows in the `NoteRegion` nearest to the control: the section, the row when only the row is concerned, the dialog when it is open. It goes at the next action. The exception is a refused action of a task row: its note stands at the row, or where the row was, and is not a `NoteRegion`. `UndoWindow` gives it to be announced, and the row scrolls it into view. A dialog that must close when it is refused, because the reason belongs beside a control of the page, is a `showConfirmation` instead of a `confirmWrite`.
- **A server that is busy for a moment** (503) has words of its own. `write(…, busyWords: true)` gives them as `Refused.words`, as the writes of tasks, members, invites, tokens, agent limits and devices do. Without it, as for the delete of a task, the screen shows its general line.
- **Several rows or switches that save at the same time** each have their own `OnceGuard`, in the state of the row. They share one `SharedNote` (`core/form/shared_note.dart`) in the state of the panel: `start()` at each press gives back what sets the words, and only the latest request can set them.

### A change shown before the answer

A `Changes` provider holds the changes, and the screen lays them over the query's data. The query's own data is never edited.

```dart
@Riverpod(keepAlive: true)
class PlaceChanges extends _$PlaceChanges with Changes<PlaceTree> {
  @override
  List<LaidChange<PlaceTree>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}

// In the write:
shown: [_ref.read(placeChangesProvider.notifier).lay(id, (tree) => renamed(tree, id, name))],

// In the screen:
final places = ref.watch(householdPlacesProvider).withChanges(ref.watch(placeChangesProvider));
```

- A change stays while its request is on its way, and then until a read that started after the answer has landed. A failed read removes nothing. A refusal takes the change away at once. Another session never sees it.
- The key names what is changed. A new change with the same key takes the place of the earlier one, so it must say the whole result ("the quantity is 4", not "one more"). Its request waits until the earlier one is answered.
- A change that waits to be sent (a run of presses on "+") is laid without a write and must be taken back by its owner: when its write starts, or before the next one is laid. Until it is sent, it may be relative ("two more"), because no read can hold it yet. On its way it says the whole result. `features/things/items/counting.dart` does this.
- When one write shows in several queries, give `shown` one change for each.
- Done, discard and undo of tasks have their own richer layer in `features/tasks/`, with the same rule. See the next part.

### Rows that are done, discarded and undone

Now and Upcoming share this. A screen does four things, as `now_screen.dart` shows:

1. It lays what this window asked for over the query, and then the rows in their undo time over that:

   ```dart
   final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider)); // or overUpcoming(...)
   final window = ref.watch(undoWindowProvider(TaskSurface.now));
   final items = window.over(lists); // by group: a section of Now, or a date of Upcoming
   ```

2. It filters the items after that, and only the open ones: `item.waiting != null || matches(item.row)`, so a filter never hides a row in its undo time.
3. It draws each row with `TaskRowCard` (`task_row_card.dart`), which does the part of the row: its keys call `done(row, group)`, `discard(row, group)` and `undo(occurrenceId)` on `undoWindowProvider(...).notifier`. One press, one request is theirs to keep. `TaskCard.onGone` calls `gone(occurrenceId)`. A row is busy when it does not wait and `taskActionsProvider` says `isBusy(occurrenceId)`.
4. It owns a `TaskRowFocus`, tells it in each build what it draws, gives it to each `TaskRowCard`, and gives its nodes to the heading of each group. A row's name there is the screen's own: `<date>/<name>` on Upcoming.

`window.topNote` is the line above the list: a note about a row that the list does not hold. The note of a row comes with its `TaskItem`. The screen listens to `window.said`, and gives each new one to `announce`.

### A create or edit form

A `ConsumerStatefulWidget` that is built once what it starts from has been read. Controllers, `FormProblem` and an `OnceGuard` live in its state, never in a provider. A later read never replaces what was typed.

```dart
enum _Field { name }

final _problem = FormProblem(_Field.values);
final _saving = OnceGuard();

_Field? _fieldOf(Refused<Object?> refused) => switch (refused.code) {
  'invalid_name' || 'place_name_taken' => _Field.name,
  _ => null,
};

void _save() => unawaited(
  _saving.run(() async {
    _problem.clear();
    final name = cleanPlaceName(_name.text);
    if (name.isEmpty) return _problem.show('Give it a name.', _Field.name);
    final outcome = await ref.read(placeWritesProvider).rename(widget.place.id, name);
    if (!mounted) return;
    switch (outcome) {
      case Done():
        widget.onSaved();
      case Refused():
        _problem.show(outcome.words ?? 'It was not saved.', _fieldOf(outcome));
      case Dropped():
    }
  }),
);
```

- **Read the fields at the press**, inside the save: `_name.text`, or the form's own object. Never send a value that `build` worked out: what was typed since the last frame is not in it.
- **One problem at a time.** `show(words, field)` puts the words at the field and moves the focus there; `changed(field)` in `onChanged` takes them away. A late answer never takes the focus from a control that the person has gone on to use: `show(words, field, keyboardStillIn(node))`, with the node of the `FocusPlace` around the form. Give the field `error: _problem.at(field)` and `focusNode: _problem.node(field)`. One function maps the server's `code` or `field` to a field. What maps to nothing is `_problem.general`: show it in a `NoteRegion` by the Save key, or above the fields when the form is short, as sign-in does.
- **While the save is on its way**, each field and key gets `busy: _saving.busy`: the form is read-only and keeps the focus. Sign-in is the exception: only its key is busy, and what is typed after Enter is not lost. On a phone, Enter in a field takes the focus away, so `onSubmitted` calls `_problem.focus(field)` before it saves. After an answer use `_problem.focusAfterAnswer(field)`, as `show` does: a field that gets the focus while it is read-only stays read-only in a browser.
- **Enter in a browser.** `ArcadeTextInput` keeps the focus by itself. Use it for every field, never a `TextField` with an action such as `go`: when the form refuses the text, Flutter's web engine leaves the ring but takes the browser's focus, and typing goes nowhere. A widget test cannot see this: press Enter on a refused field in Chromium and go on typing.
- **Save and Cancel** are one `FormKeys`. Give it to `ShellPage(menuOnPhone: false, formKeys: …)`, which pins it on a phone, and put the same widget in the page on a computer. The item form places its two keys side by side by itself.
- **After a save** the screen goes where it was opened from. `Done` and `mounted` are the only checks: with another session the outcome is `Dropped`. A small form in a page (add a place) empties itself instead, puts the focus on its first field (`focusAfterAnswer`) and announces the result.
- **Leaving with unsaved text asks nothing**, in the task editor and on the item screen. The app asks before the page closes only while a picture is on its way.

### A dialog that sends

`confirmWrite` is `showConfirmation` for a write. The dialog stays open while the request is on its way and when it is refused, with the note inside, and closes when the write is done or dropped. It answers true only for done. Announce the result after the dialog has closed, not in `send`.

```dart
final deleted = await confirmWrite(
  context,
  id: 'delete',
  barLabel: 'Delete place',
  title: 'Delete this place?',
  text: 'This cannot be undone.',
  keepLabel: 'Keep it',
  confirmLabel: 'Delete place',
  failedText: 'It was not deleted.',
  send: () => ref.read(placeWritesProvider).delete(widget.place.id),
);
if (deleted && mounted) widget.onDeleted();
```

Every dialog also closes when the widget whose `context` opened it leaves the page, but not before an answer that it waits for. So open it from the context of the thing that it is about: the row or the form. A screen that shows "this is gone" must not do so while its own delete is on its way: that takes the form, and what follows the delete, away.

A dialog of House that asks for the owner's password is `showOwnerPasswordDialog` (`features/house/owner_password_dialog.dart`).

### A list that loads more

```dart
@riverpod
class PlaceItems extends _$PlaceItems with Query<Pages<ItemRow>>, PagedQuery<ItemRow> {
  @override
  Answer<Pages<ItemRow>> build(String placeId) => query(rereadOn: {LiveEvent.items});

  @override
  Future<OnePage<ItemRow>> readPage(HomeganizrApi api, String? cursor, CancelToken cancel) async {
    final page = await api.items.listItems(placeId: placeId, cursor: cursor, cancelToken: cancel);
    return (rows: page.items, next: page.nextCursor);
  }

  @override
  Object idOf(ItemRow row) => row.id;
}
```

- The answer's data is `Pages`: the `rows` of all the pages read, and `hasMore`. The "Show more" key calls `more()` on the notifier and is busy while `answer.moreBusy`.
- Every read starts from the first page and brings as many pages as are shown: a live change never shortens the list. `more()` is the same read with one page more.
- When `answer.moreFailed`, show the failure beside the key, not above the list. The key tries again.
- A change laid over the list uses `pages.withRows(...)`.

## Session and live connection

**Who is signed in** is `sessionProvider`: `SessionUnknown`, `NotSetUp`, `SignedOut` or `SignedIn`. A screen behind the gate reads `meProvider`. Change the session only through `ref.read(sessionProvider.notifier)`:

| Call | When |
|---|---|
| `signIn(...)`, `signOut()` | The keys of those names. |
| `completeSignIn(...)` | The code of the second step, after a `SecondStepNeeded`. |
| `setUp(request)` | The first run of a server. |
| `enter(send)` | Any other request whose answer brings a session: joining, a new password. It answers false when nothing was sent, or when the server was changed meanwhile. |
| `chooseLanguage(code)`, `signOutOthers(send)` | See "Language, and other tabs". |
| `updated(me)` | A save brought back the member. An older version, or another member, is ignored. |

- A session has a number (`SessionEpoch`). Everything that belongs to the last session is dropped when the number changes, and a late answer to it changes nothing. `write` does this for every write. A request sent without it checks this first: `final same = ref.read(sessionEpochProvider).mark();` before the request, `if (!same()) return;` after it.
- A 401 with the code `not_signed_in` ends the session, unless the request belongs to an earlier one. No screen handles it.
- `liveUpdatesProvider` keeps one WebSocket open while somebody is signed in, and tells the queries what changed. A message never carries the new content, except the member's own `me.updated`. For what that one does not carry, such as two-step sign-in, a query names `LiveEvent.me`. The rules are in `docs/live-updates.md`.

**A query reacts to a live event** when it names the event:

```dart
Answer<TaskList> build() => query(rereadOn: {LiveEvent.tasks, LiveEvent.places});
```

### An app that is too old

A server can work with newer apps only. `TooOld` (`core/server/app_version.dart`) learns it in two ways: `minimumVersionProvider` reads the server's health (`serverHealthProvider`, asked at the start, after each change of server and when the live connection names another version), and any request can be answered 426 with the code `app_too_old`. It is held in memory only. It ends when the server changes or the app starts again.

While it lasts:

- `TooOldGate` (`shell/too_old.dart`) shows `TooOldScreen` in the place of the whole app, router and dialogs included. In a browser, its key loads the page again, and the address stays. On a phone, "Change the server" opens `/server`, and no other screen.
- The client sends nothing, also not through `sendAtOnce`: a request ends at once as a cancelled `NoAnswer`. So a change of server sends no sign-out to the old one. The live connection is closed, and the return of the window reads nothing.
- The session and its cookies stay. The refusal is a `TooOldAnswer`, a kind of cancelled `NoAnswer`: a screen has nothing to do for it, and a language that waits for its save goes on waiting.

A test sets the version with `appVersionProvider.overrideWithValue('1.0.0')`. Without it a test has no version, as a development build in a browser has none.

### An update is available

The server's health can also recommend a version (`recommended_app_version`). `appUpdateProvider` (`core/server/app_update.dart`) holds it while this app is older, and `UpdateSlot` (`shell/notes/update_slot.dart`) says it on every screen of a member. Nothing is blocked. "Not now" keeps the version on the device (`homeganizr.update.dismissed`), and the note comes back only for a higher one. In a browser it is always null: the server brings the web app with it.

### A server that is too old

The app on a phone can be newer than its server. The app is never blocked for that: what the server lacks says so in its place, and the rest works.

- `ServerFeature` (`core/server/server_feature.dart`) is the one list of what an older server can lack, with the first release that has each thing. A screen that needs a newer server adds its feature there, with the next release.
- `serverHasProvider(feature)` compares that release with the version in the server's health. It is false only when both are plain releases and the server's is older. "dev", "1.2.3-rc.1" and a server that has not answered yet count as new enough.
- While it is false, show a `ServerTooOldNote` in the place of the content, hide a single key, and do not watch the query, so that no request goes.
- A field that a released request did not have goes through `ref.ifServerHas(feature, value)`: an older server refuses a request with a field that it does not know.
- When the live connection names another version than the health, the health is asked again. So the notes go by themselves after an upgrade.
- `oldestServer`, beside `ServerFeature`, is the oldest server the app works with at all: below it the app cannot read tasks. While `serverTooOldProvider` is not null, `ServerTooOldScreen` (`shell/too_old.dart`) stands in the place of the app, and the client sends the health request and nothing else. No live connection runs then, so the health is asked again when the app comes to the front and with "Try again". After an upgrade, every read that was held back is asked again. The refresh of the reminders in the background starts with nothing in memory, so it asks for the health first, and a server that is too old gets no other question. "An app that is too old" wins over it.

In a test, answer `GET /api/v1/health` with `healthOf(null, version: '0.0.9')` (`test/features/demo.dart`).

### A demo

A server can be a demo: its household is made up, it sends no email, and at a regular time everything goes back to how it began. `core/server/server_health.dart` reads the server's health, once for this and for the version, and asks again when that time has passed, after a session that ended by itself, and when the live connection names another version. A failure is silent: without an answer the app is that of a normal server.

- `demoProvider` is null on a normal server. Where a text promises an email, show in a demo a text that promises none.
- `isPublicDemoProvider` is true when many people share the one account. The server then refuses the operations marked `x-public-demo: refused` in the contract. In the place of the form or the key of such an operation, show a `DemoNote`. The app may not know that the server is a demo, so the place must also show the server's words for the refusal `not_in_public_demo`, and no general line.
- `DemoBanner` is the line that every screen of a demo has. `ShellPage` and `AuthLayout` bring it. A screen with a `Scaffold` of its own puts it there itself.

In a test, `onDemo` (`test/features/demo.dart`) makes the server a demo.

### Before sign-out

Work that must reach the server before the session ends is a `BeforeSignOut` job (`core/session/before_sign_out.dart`). A kept provider of the feature registers it once: `ref.onDispose(ref.read(signOutJobsProvider).add(job))`.

- `send()` sends what waits at once and gives a future: false when something was not saved. It gives null when nothing is on its way. It is asked again until then, so work added during the wait counts too. All jobs together get 3 seconds.
- `stop()` gives up what is still on its way, right before the request, and also when the session ends by another road. `lost` tells of an earlier loss that the member has not seen.
- `kind` is what the sign-in screen says was possibly not saved (`notSavedProvider`). Null: it says nothing, as for a new order of places.
- While `Session.isSigningOut` is true, start nothing new. Add the kind to `notSavedProvider` instead.

`sendAtOnce` (`core/api/api.dart`) is for a request that must survive a closing page: the generated client sends from a timer, which a closing page does not run. `watchWindowProvider` tells when the window is hidden or closed. `write` carries such a request too, with `(_) async => Item.fromJson(await sendAtOnce(…) as Map<String, Object?>)`: without a change that waits for its turn, it leaves in the moment of the call.

### Another member

When another member takes over, or the session ends, these go by themselves: the screens with their forms and scroll, the dialogs, the answers of queries, and the pictures in memory. **A kept provider of your own does not.** Watch `sessionNumberProvider` in its `build`, and it starts empty in each session.

### Language, and other tabs

- **`Session.chooseLanguage(code)`** is the one call of a language control for a member. It shows at once, saves on the account and survives a closing page. Until the server confirms it, the choice lies over every copy of the member (`pending_language.dart`); a refusal takes it back. Before sign-in, `currentLanguageProvider.notifier.choose` is enough. Other tabs follow both.
- **`Session.signOutOthers(send)`** goes around the request of "Sign out everywhere else", and that request is sent in no other way. The server replaces the browser's own session in its answer, so meanwhile this window and the other tabs wait before they ask whether their session is over (`signing_out_others.dart`). What a tab says only delays the question: the server's answer decides. "Sign out" waits for that answer too, for 10 seconds at most: the new cookie would sign the browser in again. When the window is hidden or closed meanwhile, it goes at once. If the answer to "Sign out everywhere else" of another tab is then still on its way, that answer can sign the browser in again.

On phones there is one window and no other tab. Storage is the app's own preferences (`core/device/device_other.dart`), which are not encrypted: no secret goes there. The time zones come from a package (`core/device/time_zones_other.dart`).

## Routes and queries

### Add a route

Each feature exports its list of routes from `features/<area>/routes.dart`, and `core/routing/router.dart` joins the lists:

```dart
screenRoute('/tasks', (context, state) => const AllTasksScreen()),
```

- Use `screenRoute`, not `GoRoute`: screens change without a slide.
- The routes of tasks, things and house stand behind the gate. Such a screen is built only when a member is signed in. Nobody signed in: the gate leads to `/signin?from=<address>`, and the sign-in comes back. The router does both; a sign-in screen does not navigate.
- **The first run.** When nobody is signed in, the session also asks whether the server has its household. Until it has one (`NotSetUp`), `requireHousehold` (`core/routing/gates.dart`) leads every address to `/setup`. After that, `/setup` leads to Now.
- A fixed address stands before one with a parameter: `/tasks/new` before `/tasks/:taskId`.

### Links from an email

`/join` and `/reset-password` carry a secret after `#`. It never reaches the router, and it leaves the address when the app starts. `takeEmailLinks()` (`features/auth/links/`) reads it in `main.dart`, before Flutter reads the address, and holds it in memory only. Never log it, store it or put it in an address.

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
- The options of `query` are documented on it: `staleAfter`, `followsLanguage` for sentences that the server made, `dayOf` for an answer that depends on today.
- After a write, call `reread()`, or `put(data)` when the write brought the new content back. Do not use `ref.invalidate`: it drops the answer on screen, and the screen goes empty.
- Name a provider after what it holds (`TaskLists`), not after the screen. Riverpod adds `Provider`.
- A write goes through `write` (see "How a write and a form are built"). Riverpod tries nothing again by itself (`main.dart`).

### Shared data and helpers

| Need | Use |
|---|---|
| The household's day, as `2026-12-05`. Null when the device does not know the time zone | `householdDayProvider` |
| The household's members | `householdMembersProvider` |
| The places as a tree: rooms, path, room of a place | `householdPlacesProvider`, `PlaceTree` |
| A day, a time or a list in the member's language and time format | `formatProvider` |
| Search without accents | `fold` (`core/format/fold.dart`) |
| Search without accents that forgives one typing mistake | `matches` (`core/format/search.dart`) |
| A path in one line, two place names compared as the server does, the depth of a place | `pathText`, `sameName`, `cleanPlaceName`, `pathLimit`, `PlaceTree.heightOf` (`core/household/place_tree.dart`) |
| A stored picture as an image, with the session on a phone | `storedPicture(ref, picture, large: …)` (`features/things/pictures/pictures.dart`) |
| Choosing a place | `showPlacePicker`, `showPlaceMove` ([The place choice](#the-place-choice)) |
| Choosing an item | `showItemPicker` ([The place choice](#the-place-choice)) |
| The results of a search for things and places, asked for once the typing stops | `SearchAnswer` (`features/things/find/search_answer.dart`) |
| When a task is next, in the words of All tasks | `nextWords` (`features/tasks/next_words.dart`) |
| The name of a person or a token without the spaces around it, as the server drops them. Not `trim`, which also drops what the server must refuse | `trimSpaces` (`core/form/trim_spaces.dart`) |
| A place or an item that is deleted or unknown | `Gone` (`features/things/gone.dart`): the title, and the way back, which takes the focus |
| One press, one request | `OnceGuard` (`design/once_guard.dart`) |

### The place choice

`features/things/place_picker/place_picker.dart` serves every feature: import it from there. It opens a tall sheet, reads the places by itself, and gives the focus back to the key that opened it. It answers the chosen place, or null when nothing was chosen.

```dart
final place = await showPlacePicker(
  context,
  title: texts.pickerChooseTitle,
  start: placeId, // null, or a place that has gone: Home
  confirmLabel: (here) => here.parentId == null ? texts.chipNoPlace : texts.pickerChooseHere,
);
if (place == null || !mounted) return;
setState(() => placeId = place.parentId == null ? null : place.id); // Home means "No place" for a task
```

- When the choice is itself a change on the server (an item that moves), give it `send`. It answers null when the change is made, or the words of the refusal, which show in the sheet. The keys are busy meanwhile, and one press sends once: add no guard of your own. Give `current` too, so that choosing the place where the thing is already sends nothing.
- `showPlaceMove` moves a place. It has the rules of a move: into itself, too deep, a name already there.
- `showItemPicker` (`features/things/item_picker/item_picker.dart`) chooses an item in the same sheet. `PlaceBrowser` (`place_browser.dart`) is what the two share: the search field, the path and the levels. A change of how the places are gone through belongs there.

## Tests

- Tests mirror `lib/`. Tests of the scripts are in `test/tool/`.
- A test of code that calls the API replaces the adapter of `dioProvider` (`test/core/api/api_test.dart`).
- `test/core/support.dart` has a server, a socket and a clock that the test holds. `coreTest` starts it, `core.wait(duration)` moves the time, and `Held` keeps an answer back until the test gives it. Await a request with `core.done(...)`: a plain `await` never ends, because the time stands still. Copy `test/core/query/example_test.dart` for the first test of a screen.
- One press, one request: each control that sends has a test that presses twice and counts the requests.

### How screens are tested

`test/features/support.dart` opens the whole app: theme, texts, routes and frame. Only the server, the socket and the clock are replaced.

```dart
screenTest('an empty day says so', (core) async {
  core.server.handlers['GET /api/v1/now'] = (_) => json(200, sent.now());
  await openApp(core, '/now', me: member());
  expect(find.text('Nothing planned for today'), findsOneWidget);
}, size: phone);
```

- `setUpAll(loadFonts)`: without the fonts, no measure of a text is right.
- Find a control by its identifier (`byId('button.now.retry')`), and read what a person sees as text.
- `tabTo`, `isFocused`, `bodyOf` (what a request sent) and `saidIn` (what was announced) are in the same file.
- Build the server's JSON in one file for the feature (`test/features/tasks/entries.dart`). It goes through the generated client, so a field that the contract does not have fails the test.
- Each screen has a test for: its content and order (`linksIn`) on the phone and the computer; loading, empty and failed; "Try again" and where the focus is after it; each live event that it follows; and one press, one request.
- `expectWordsApart` finds texts that lie on each other. Try it with French and Spanish too.
- A widget test does not see the browser. Try the screen in Chromium as well, at 375px and 1280px and in the three languages. A signed-in member's own language wins over the browser's: change it on the member. Try a password manager there too.
