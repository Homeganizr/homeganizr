---
title: Phone apps
summary: Build the app for phones and tablets, and know which versions the server accepts.
weight: 9
---

# Phone apps

The web app comes with the server, so it needs no work. The project publishes the server only. It does not publish a phone app in an app store. You can build the app yourself from the repository.

Build the same version as your server: check out its tag first. The full steps are in the file [`app/README.md`](../../app/README.md), in the part "Phones and tablets". The tool `mise` installs most of what the build needs from the repository. The parts below name the rest.

## Android

You need the Android SDK and Java. Make a signing key, describe it in `app/android/key.properties`, then run `mise run app:android:release`. Keep the key: Android accepts an update only if it has the same one.

## iPhone and iPad

You need a Mac with Xcode. Run `mise run app:setup`. Open `app/ios/Runner.xcworkspace`, choose the target Runner and your own team, choose your device and the Release configuration, and run. To send builds through TestFlight (Apple's test service), you need a paid Apple developer account.

## Address and certificate

The app connects only to an `https` address. A certificate from a public authority is the simple way. An iPhone also accepts your own authority if you install it and trust it in Settings. An Android phone does not.

## Oldest app that the server accepts

Each server release states the oldest app version it works with. Server version `0.0.10` and later need app `0.0.10` or later. There is no setting for this. An older app shows "This app is too old for the server". See [New versions](../using/updates.md).

Each server release can also recommend an app version. An app that is older, but not too old, keeps working and shows the note "An update of the app is available." There is no setting for this either.
