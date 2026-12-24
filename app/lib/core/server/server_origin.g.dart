// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'server_origin.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What a phone keeps of its server. `main` puts the stored one here. In a browser it stays empty.

@ProviderFor(serverRecord)
final serverRecordProvider = ServerRecordProvider._();

/// What a phone keeps of its server. `main` puts the stored one here. In a browser it stays empty.

final class ServerRecordProvider
    extends $FunctionalProvider<ServerRecord, ServerRecord, ServerRecord>
    with $Provider<ServerRecord> {
  /// What a phone keeps of its server. `main` puts the stored one here. In a browser it stays empty.
  ServerRecordProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverRecordProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverRecordHash();

  @$internal
  @override
  $ProviderElement<ServerRecord> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ServerRecord create(Ref ref) {
    return serverRecord(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ServerRecord value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ServerRecord>(value),
    );
  }
}

String _$serverRecordHash() => r'989e1942873832015d304c409b616c563adc4fd7';

/// Where the server is, such as `https://home.example.org`. In a browser it is the page's own origin. On a phone it is
/// the address that the member gave, or null before that: the app then shows only the screen that asks for it, so every
/// other screen may take it as given.
///
/// Watch it. After a change, everything that was read from the server before is gone.

@ProviderFor(serverOrigin)
final serverOriginProvider = ServerOriginProvider._();

/// Where the server is, such as `https://home.example.org`. In a browser it is the page's own origin. On a phone it is
/// the address that the member gave, or null before that: the app then shows only the screen that asks for it, so every
/// other screen may take it as given.
///
/// Watch it. After a change, everything that was read from the server before is gone.

final class ServerOriginProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  /// Where the server is, such as `https://home.example.org`. In a browser it is the page's own origin. On a phone it is
  /// the address that the member gave, or null before that: the app then shows only the screen that asks for it, so every
  /// other screen may take it as given.
  ///
  /// Watch it. After a change, everything that was read from the server before is gone.
  ServerOriginProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverOriginProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverOriginHash();

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    return serverOrigin(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$serverOriginHash() => r'f848f764d057132e39a34ffc24749efce53431ed';

@ProviderFor(serverCheck)
final serverCheckProvider = ServerCheckProvider._();

final class ServerCheckProvider
    extends $FunctionalProvider<CheckServer, CheckServer, CheckServer>
    with $Provider<CheckServer> {
  ServerCheckProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverCheckProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverCheckHash();

  @$internal
  @override
  $ProviderElement<CheckServer> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  CheckServer create(Ref ref) {
    return serverCheck(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CheckServer value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CheckServer>(value),
    );
  }
}

String _$serverCheckHash() => r'f24973b93da4f2a0bd48746bb7349ed6ba31a39b';
