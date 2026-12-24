// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(authWrites)
final authWritesProvider = AuthWritesProvider._();

final class AuthWritesProvider
    extends $FunctionalProvider<AuthWrites, AuthWrites, AuthWrites>
    with $Provider<AuthWrites> {
  AuthWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authWritesHash();

  @$internal
  @override
  $ProviderElement<AuthWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AuthWrites create(Ref ref) {
    return authWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AuthWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AuthWrites>(value),
    );
  }
}

String _$authWritesHash() => r'd4e764a9538ffb7ca8025e5be4b3225785999867';
