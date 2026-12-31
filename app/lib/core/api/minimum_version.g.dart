// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'minimum_version.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Compares the version of this app with the oldest one that the server works with, each time that the server says it
/// ([ServerHealth]). `HomeganizrApp` starts it, and with it the question to the server. Nothing waits for it. Without an
/// answer nothing happens: the server refuses the requests of an app that is too old all the same.

@ProviderFor(minimumVersion)
final minimumVersionProvider = MinimumVersionProvider._();

/// Compares the version of this app with the oldest one that the server works with, each time that the server says it
/// ([ServerHealth]). `HomeganizrApp` starts it, and with it the question to the server. Nothing waits for it. Without an
/// answer nothing happens: the server refuses the requests of an app that is too old all the same.

final class MinimumVersionProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Compares the version of this app with the oldest one that the server works with, each time that the server says it
  /// ([ServerHealth]). `HomeganizrApp` starts it, and with it the question to the server. Nothing waits for it. Without an
  /// answer nothing happens: the server refuses the requests of an app that is too old all the same.
  MinimumVersionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'minimumVersionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$minimumVersionHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return minimumVersion(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$minimumVersionHash() => r'1e129f7804e57002276e74b118adf076a3c52723';
