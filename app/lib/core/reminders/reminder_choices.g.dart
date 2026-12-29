// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reminder_choices.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The choices of the member who is signed in. The server does not know them.

@ProviderFor(ReminderSettings)
final reminderSettingsProvider = ReminderSettingsProvider._();

/// The choices of the member who is signed in. The server does not know them.
final class ReminderSettingsProvider
    extends $NotifierProvider<ReminderSettings, ReminderChoices> {
  /// The choices of the member who is signed in. The server does not know them.
  ReminderSettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reminderSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reminderSettingsHash();

  @$internal
  @override
  ReminderSettings create() => ReminderSettings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReminderChoices value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReminderChoices>(value),
    );
  }
}

String _$reminderSettingsHash() => r'b6027a7dbf2abe95fe7dee7ea1f4c403f92f6986';

/// The choices of the member who is signed in. The server does not know them.

abstract class _$ReminderSettings extends $Notifier<ReminderChoices> {
  ReminderChoices build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ReminderChoices, ReminderChoices>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ReminderChoices, ReminderChoices>,
              ReminderChoices,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
