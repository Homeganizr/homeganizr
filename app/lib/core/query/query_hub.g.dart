// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'query_hub.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(queryHub)
final queryHubProvider = QueryHubProvider._();

final class QueryHubProvider
    extends $FunctionalProvider<QueryHub, QueryHub, QueryHub>
    with $Provider<QueryHub> {
  QueryHubProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'queryHubProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$queryHubHash();

  @$internal
  @override
  $ProviderElement<QueryHub> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  QueryHub create(Ref ref) {
    return queryHub(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(QueryHub value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<QueryHub>(value),
    );
  }
}

String _$queryHubHash() => r'0e58c23442b88080d78185bf1304431a23c92855';
