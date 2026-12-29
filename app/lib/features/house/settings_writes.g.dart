// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Saves the household's time zone.

@ProviderFor(settingsWrites)
final settingsWritesProvider = SettingsWritesProvider._();

/// Saves the household's time zone.

final class SettingsWritesProvider
    extends $FunctionalProvider<SettingsWrites, SettingsWrites, SettingsWrites>
    with $Provider<SettingsWrites> {
  /// Saves the household's time zone.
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
