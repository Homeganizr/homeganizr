// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Saves the household's time zone, and the member's own time format. The language is `Session.chooseLanguage`.

@ProviderFor(settingsWrites)
final settingsWritesProvider = SettingsWritesProvider._();

/// Saves the household's time zone, and the member's own time format. The language is `Session.chooseLanguage`.

final class SettingsWritesProvider
    extends $FunctionalProvider<SettingsWrites, SettingsWrites, SettingsWrites>
    with $Provider<SettingsWrites> {
  /// Saves the household's time zone, and the member's own time format. The language is `Session.chooseLanguage`.
  SettingsWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'settingsWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$settingsWritesHash();

  @$internal
  @override
  $ProviderElement<SettingsWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SettingsWrites create(Ref ref) {
    return settingsWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SettingsWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SettingsWrites>(value),
    );
  }
}

String _$settingsWritesHash() => r'9e17f94e58927fff61fead3fa81d3239f6f310db';

@ProviderFor(TimeFormatSave)
final timeFormatSaveProvider = TimeFormatSaveProvider._();

final class TimeFormatSaveProvider
    extends $NotifierProvider<TimeFormatSave, TimeFormatSaveState> {
  TimeFormatSaveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'timeFormatSaveProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$timeFormatSaveHash();

  @$internal
  @override
  TimeFormatSave create() => TimeFormatSave();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TimeFormatSaveState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TimeFormatSaveState>(value),
    );
  }
}

String _$timeFormatSaveHash() => r'12d4a0af402d2f759c7017770b46a8ecf9285c82';

abstract class _$TimeFormatSave extends $Notifier<TimeFormatSaveState> {
  TimeFormatSaveState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TimeFormatSaveState, TimeFormatSaveState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TimeFormatSaveState, TimeFormatSaveState>,
              TimeFormatSaveState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
