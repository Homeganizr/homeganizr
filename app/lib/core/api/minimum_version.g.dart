// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'minimum_version.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Asks the server once which versions of the app it works with: at the start, and after each change of server.
/// `HomeganizrApp` starts it, and nothing waits for it. Without an answer nothing happens: the server refuses the
/// requests of an app that is too old all the same.

@ProviderFor(minimumVersion)
final minimumVersionProvider = MinimumVersionProvider._();

/// Asks the server once which versions of the app it works with: at the start, and after each change of server.
/// `HomeganizrApp` starts it, and nothing waits for it. Without an answer nothing happens: the server refuses the
/// requests of an app that is too old all the same.

final class MinimumVersionProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Asks the server once which versions of the app it works with: at the start, and after each change of server.
  /// `HomeganizrApp` starts it, and nothing waits for it. Without an answer nothing happens: the server refuses the
  /// requests of an app that is too old all the same.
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

String _$minimumVersionHash() => r'a172761c53c30c1afe37a61662ae0e6fef537b72';
