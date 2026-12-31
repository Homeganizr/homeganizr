import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's own code on a phone: `MainActivity.kt` and `AppDelegate.swift`.
const _phone = MethodChannel('homeganizr/secret');

/// Tells Android that a secret can be read on the screen, so that the list of recent apps keeps no picture of it. One for
/// each widget that shows a secret: set [shows] to false when the widget goes. iOS covers every screen by itself.
class SecretOnScreen {
  static int _count = 0;
  bool _shows = false;

  set shows(bool shows) {
    if (shows == _shows) return;
    _shows = shows;
    _count += shows ? 1 : -1;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _count != (shows ? 1 : 0)) return;
    _phone.invokeMethod<void>('shows', shows).ignore();
  }
}

/// Copies [secret]. A phone does not show it in a preview (Android), and does not give it to other devices (iOS).
Future<void> copySecret(String secret) =>
    kIsWeb ? Clipboard.setData(ClipboardData(text: secret)) : _phone.invokeMethod<void>('copy', secret);

/// Opens [address], which starts with `otpauth:` and holds a secret, in an app that makes codes. False when the phone has
/// none. Not for a browser.
Future<bool> openAuthenticator(String address) async {
  try {
    return await _phone.invokeMethod<bool>('open', address) ?? false;
  } on Exception {
    return false; // What the phone said is not kept: it can hold the address.
  }
}
