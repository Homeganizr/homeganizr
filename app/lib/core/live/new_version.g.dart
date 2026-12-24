// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'new_version.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The version of this build. A test replaces it.

@ProviderFor(ownVersion)
final ownVersionProvider = OwnVersionProvider._();

/// The version of this build. A test replaces it.

final class OwnVersionProvider
    extends $FunctionalProvider<String, String, String>
    with $Provider<String> {
  /// The version of this build. A test replaces it.
  OwnVersionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownVersionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownVersionHash();

  @$internal
  @override
  $ProviderElement<String> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String create(Ref ref) {
    return ownVersion(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$ownVersionHash() => r'3f2fba5ab6a8ab477ec3b8922a71ef7e52bfe626';

/// Whether the server has said in a `hello` that it runs another release. Once it has, this stays true until the page is
/// loaded again: a later `hello`, a closed connection and a sign-out do not take it back.

@ProviderFor(NewVersion)
final newVersionProvider = NewVersionProvider._();

/// Whether the server has said in a `hello` that it runs another release. Once it has, this stays true until the page is
/// loaded again: a later `hello`, a closed connection and a sign-out do not take it back.
final class NewVersionProvider extends $NotifierProvider<NewVersion, bool> {
  /// Whether the server has said in a `hello` that it runs another release. Once it has, this stays true until the page is
  /// loaded again: a later `hello`, a closed connection and a sign-out do not take it back.
  NewVersionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'newVersionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$newVersionHash();

  @$internal
  @override
  NewVersion create() => NewVersion();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$newVersionHash() => r'e33ce1e80c954d00b193c68347fb24ed5653a5a0';

/// Whether the server has said in a `hello` that it runs another release. Once it has, this stays true until the page is
/// loaded again: a later `hello`, a closed connection and a sign-out do not take it back.

abstract class _$NewVersion extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
