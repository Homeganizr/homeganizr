// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'today.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Today in the household, as the server writes a day (`2026-12-05`). It changes by itself when the household's day
/// turns, by the server's clock.
///
/// Null when nobody is signed in, and when the device does not know the household's time zone. Then use the day in the
/// server's answer.

@ProviderFor(HouseholdDay)
final householdDayProvider = HouseholdDayProvider._();

/// Today in the household, as the server writes a day (`2026-12-05`). It changes by itself when the household's day
/// turns, by the server's clock.
///
/// Null when nobody is signed in, and when the device does not know the household's time zone. Then use the day in the
/// server's answer.
final class HouseholdDayProvider
    extends $NotifierProvider<HouseholdDay, String?> {
  /// Today in the household, as the server writes a day (`2026-12-05`). It changes by itself when the household's day
  /// turns, by the server's clock.
  ///
  /// Null when nobody is signed in, and when the device does not know the household's time zone. Then use the day in the
  /// server's answer.
  HouseholdDayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'householdDayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$householdDayHash();

  @$internal
  @override
  HouseholdDay create() => HouseholdDay();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$householdDayHash() => r'ba45a2c3a01967dd301394eda2b8703145b3c592';

/// Today in the household, as the server writes a day (`2026-12-05`). It changes by itself when the household's day
/// turns, by the server's clock.
///
/// Null when nobody is signed in, and when the device does not know the household's time zone. Then use the day in the
/// server's answer.

abstract class _$HouseholdDay extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
