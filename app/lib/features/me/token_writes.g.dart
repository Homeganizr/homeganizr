// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'token_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(tokenWrites)
final tokenWritesProvider = TokenWritesProvider._();

final class TokenWritesProvider
    extends $FunctionalProvider<TokenWrites, TokenWrites, TokenWrites>
    with $Provider<TokenWrites> {
  TokenWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tokenWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tokenWritesHash();

  @$internal
  @override
  $ProviderElement<TokenWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TokenWrites create(Ref ref) {
    return tokenWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TokenWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TokenWrites>(value),
    );
  }
}

String _$tokenWritesHash() => r'988f1ad68e281c61f501fd1047a70a1adb8dfb1d';
