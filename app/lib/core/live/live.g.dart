// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'live.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(liveSocket)
final liveSocketProvider = LiveSocketProvider._();

final class LiveSocketProvider
    extends $FunctionalProvider<OpenLiveSocket, OpenLiveSocket, OpenLiveSocket>
    with $Provider<OpenLiveSocket> {
  LiveSocketProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'liveSocketProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$liveSocketHash();

  @$internal
  @override
  $ProviderElement<OpenLiveSocket> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OpenLiveSocket create(Ref ref) {
    return liveSocket(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OpenLiveSocket value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OpenLiveSocket>(value),
    );
  }
}

String _$liveSocketHash() => r'0f4ef2e47f2cbb8bf12e98334e236433d7a37370';

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.

@ProviderFor(liveUpdates)
final liveUpdatesProvider = LiveUpdatesProvider._();

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.

final class LiveUpdatesProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
  /// the front. `HomeganizrApp` starts it. No screen needs it.
  LiveUpdatesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'liveUpdatesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$liveUpdatesHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return liveUpdates(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$liveUpdatesHash() => r'482c3c0bf4e6f1372618351542f56607b87196d0';
