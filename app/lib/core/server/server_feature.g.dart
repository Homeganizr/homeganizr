// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'server_feature.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
/// place of the content, or hide a single key, and send no request for it.
///
/// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
/// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.

@ProviderFor(serverHas)
final serverHasProvider = ServerHasFamily._();

/// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
/// place of the content, or hide a single key, and send no request for it.
///
/// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
/// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.

final class ServerHasProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
  /// place of the content, or hide a single key, and send no request for it.
  ///
  /// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
  /// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.
  ServerHasProvider._({
    required ServerHasFamily super.from,
    required ServerFeature super.argument,
  }) : super(
         retry: null,
         name: r'serverHasProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$serverHasHash();

  @override
  String toString() {
    return r'serverHasProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as ServerFeature;
    return serverHas(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ServerHasProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$serverHasHash() => r'1adfae5267e4556863c5f82eb9122e944e85c812';

/// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
/// place of the content, or hide a single key, and send no request for it.
///
/// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
/// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.

final class ServerHasFamily extends $Family
    with $FunctionalFamilyOverride<bool, ServerFeature> {
  ServerHasFamily._()
    : super(
        retry: null,
        name: r'serverHasProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
  /// place of the content, or hide a single key, and send no request for it.
  ///
  /// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
  /// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.

  ServerHasProvider call(ServerFeature feature) =>
      ServerHasProvider._(argument: feature, from: this);

  @override
  String toString() => r'serverHasProvider';
}
