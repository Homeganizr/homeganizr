// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reminders.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The notifications of a phone or a tablet. Null in a browser, which has none: no setting shows there, and nothing is
/// read for them. `main` puts the device here.

@ProviderFor(reminderDevice)
final reminderDeviceProvider = ReminderDeviceProvider._();

/// The notifications of a phone or a tablet. Null in a browser, which has none: no setting shows there, and nothing is
/// read for them. `main` puts the device here.

final class ReminderDeviceProvider
    extends
        $FunctionalProvider<ReminderDevice?, ReminderDevice?, ReminderDevice?>
    with $Provider<ReminderDevice?> {
  /// The notifications of a phone or a tablet. Null in a browser, which has none: no setting shows there, and nothing is
  /// read for them. `main` puts the device here.
  ReminderDeviceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reminderDeviceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reminderDeviceHash();

  @$internal
  @override
  $ProviderElement<ReminderDevice?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ReminderDevice? create(Ref ref) {
    return reminderDevice(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReminderDevice? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReminderDevice?>(value),
    );
  }
}

String _$reminderDeviceHash() => r'37a41af34c42c27e7c3284ed5f8625380ecccd03';

/// Keeps the notifications of the device in line with what the app reads, while the member has a switch on. The server
/// sends none. `HomeganizrApp` starts it.
///
/// - Every fresh read, and every change of the choices, the language or the time format, plans them again. The queries
///   read when the app comes to the front, after a live event and when the day turns.
/// - A session that ends takes all of them back. After "Sign out", with another server and with another member, the
///   choices go too, with what was said about the things. A refresh in the background finds nothing wanted then, and ends itself.
/// - Without an answer from the server, what was planned stays.

@ProviderFor(reminders)
final remindersProvider = RemindersProvider._();

/// Keeps the notifications of the device in line with what the app reads, while the member has a switch on. The server
/// sends none. `HomeganizrApp` starts it.
///
/// - Every fresh read, and every change of the choices, the language or the time format, plans them again. The queries
///   read when the app comes to the front, after a live event and when the day turns.
/// - A session that ends takes all of them back. After "Sign out", with another server and with another member, the
///   choices go too, with what was said about the things. A refresh in the background finds nothing wanted then, and ends itself.
/// - Without an answer from the server, what was planned stays.

final class RemindersProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Keeps the notifications of the device in line with what the app reads, while the member has a switch on. The server
  /// sends none. `HomeganizrApp` starts it.
  ///
  /// - Every fresh read, and every change of the choices, the language or the time format, plans them again. The queries
  ///   read when the app comes to the front, after a live event and when the day turns.
  /// - A session that ends takes all of them back. After "Sign out", with another server and with another member, the
  ///   choices go too, with what was said about the things. A refresh in the background finds nothing wanted then, and ends itself.
  /// - Without an answer from the server, what was planned stays.
  RemindersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'remindersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$remindersHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return reminders(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$remindersHash() => r'901adf49a4791c50ec79789e169e73ef7dccf729';
