// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'format.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Dates, times and numbers in the person's language and time format. A screen never writes one by hand.
///
/// A day is a string as the server writes it (`2026-12-05`), and stays that day in every time zone.

@ProviderFor(format)
final formatProvider = FormatProvider._();

/// Dates, times and numbers in the person's language and time format. A screen never writes one by hand.
///
/// A day is a string as the server writes it (`2026-12-05`), and stays that day in every time zone.

final class FormatProvider extends $FunctionalProvider<Format, Format, Format>
    with $Provider<Format> {
  /// Dates, times and numbers in the person's language and time format. A screen never writes one by hand.
  ///
  /// A day is a string as the server writes it (`2026-12-05`), and stays that day in every time zone.
  FormatProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'formatProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$formatHash();

  @$internal
  @override
  $ProviderElement<Format> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Format create(Ref ref) {
    return format(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Format value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Format>(value),
    );
  }
}

String _$formatHash() => r'6112d0b9fc7cf029f3d945d8cc19a16f9a8c3af3';
