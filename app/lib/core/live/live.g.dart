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

String _$liveSocketHash() => r'eeb124d1a5bcd546e83360b586bd01f8aedbb744';

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.
///
/// A phone sleeps in the background: its clocks stand still and its socket dies without a word. So on the way back the
/// time is set right, the household's day turns, and the connection opens again.
///
/// An app that is too old for its server ([TooOld]) has no connection, and the return of the window changes nothing.

@ProviderFor(liveUpdates)
final liveUpdatesProvider = LiveUpdatesProvider._();

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.
///
/// A phone sleeps in the background: its clocks stand still and its socket dies without a word. So on the way back the
/// time is set right, the household's day turns, and the connection opens again.
///
/// An app that is too old for its server ([TooOld]) has no connection, and the return of the window changes nothing.

final class LiveUpdatesProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
  /// the front. `HomeganizrApp` starts it. No screen needs it.
  ///
  /// A phone sleeps in the background: its clocks stand still and its socket dies without a word. So on the way back the
  /// time is set right, the household's day turns, and the connection opens again.
  ///
  /// An app that is too old for its server ([TooOld]) has no connection, and the return of the window changes nothing.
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

String _$liveUpdatesHash() => r'6e1ecc27b82eb45ff9c4959445956d30c4ca368c';
