---
title: The Me screen
summary: Your name, colour, email, password, two-step sign-in, language and devices.
weight: 14
---

# The Me screen

Press the key with your first letter to open "Me". Only you can change what is here.

| Part | What you can do |
|---|---|
| "Profile" | Change your name and "Colour". Two members cannot have the same colour. Press "Save". |
| "Email" | Change the email that you sign in with. |
| "Password" | Change your password. |
| "Two-step sign-in" | Ask for a code from your phone at each sign-in. |
| "Language" | See [Languages](languages.md). |
| "Time format" | Choose "12-hour" or "24-hour". |
| "Notifications" | Phone and tablet only. See [Notifications](notifications.md). |
| "Devices" | See and remove your devices. |
| "Agents" | See [Agents](agents.md). |
| "Delete account" | Delete your account for good. |

"Sign out" at the bottom signs out this device.

## Change your email

1. Type the new address and your password. Press "Send the link".
2. Open the link that arrives at the new address.
3. Type your password and press "Use this email".

Your email does not change until you do the last step. The old address gets a short note. You can press "Cancel the change" while the change waits.

## Change your password

Type your current password and the new one. Press "Change password". This device stays signed in. Each other device is signed out.

## Two-step sign-in

With two-step sign-in, a password is not enough to sign in to your account. The app also asks for a code of 6 digits. An authenticator app on your phone shows this code and changes it every 30 seconds. Any app that reads a QR code for "TOTP" codes works, and many password managers do too. It is off until you turn it on.

To turn it on:

1. Under "Two-step sign-in", type your password and press "Turn on".
2. Scan the QR code with your authenticator app, or copy the key into it. On a phone or tablet, you can also press "Open in an authenticator app".
3. Type the code that the authenticator app shows and press "Confirm". You have 15 minutes.
4. Copy the 10 recovery codes and keep them somewhere safe. The app shows them only this once.

From then on, the app asks for a code at every sign-in, on every device. Devices that are signed in stay signed in. Agents work as before.

After 10 wrong codes, codes from the authenticator app do not work for 15 minutes. Each further wrong code makes the wait longer, up to a day. Only someone who has your password can cause this. If it was not you, use a recovery code to sign in, and choose a new password. The wait goes on until it ends, but nobody can make it longer without the new password.

A recovery code signs you in when you do not have your authenticator app. Each one works once. The panel shows how many are left. To replace them all, press "Make new recovery codes" and give your password and a code from your authenticator app.

To turn it off, press "Turn off" and give your password and a code. A recovery code works here too. If you change phones, turn it off and on again to add the new one.

If you lost your phone and your recovery codes, the owner can [turn it off for you](house.md). If you are the owner, the person who runs the server [can do it](../hosting/troubleshooting.md).

## Devices

A device that you signed in on is remembered, so that wrong guesses by other people do not hold you up. The list shows each browser or phone app and when you last used it. You can have 10. A device leaves the list after 90 days without use.

Press "Remove", then "Remove device" to confirm, to sign out and forget a device. Press "Sign out everywhere else", then the key of the same name to confirm, to do this for every device except this one. Agent tokens and connected assistants stay.

## Delete your account

1. Go to "Delete account" and read the warning.
2. Type your password and press "Delete my account".

You are signed out on every device, and your agent tokens and connected assistants stop working. Your tasks stay in the household, with nobody on them. You get an email about it. You cannot undo this.

Your name and your email address are erased from the server, with your password, your devices, your agent tokens and your connected assistants. What you did stays in the history of a task, as done by "Former member". Text that someone typed in a task, a place or an item stays as it is, also when it contains your name. A backup made before you deleted your account still holds your name and your address, for as long as that backup is kept.

The owner must first [make another member the owner](house.md). The last member of a household cannot delete their account in the app. To remove everything, remove the data on the server.
