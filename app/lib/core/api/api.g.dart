// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The one HTTP client. It logs nothing.
///
/// It notes the session in which each request is sent. When the answer is "not signed in", it tells the session. On a
/// phone it also carries the session ([SessionAdapter]); a browser does that by itself.
///
/// While the app is too old for its server ([TooOld]), it sends nothing: a request ends as a cancelled one at once.

@ProviderFor(dio)
final dioProvider = DioProvider._();

/// The one HTTP client. It logs nothing.
///
/// It notes the session in which each request is sent. When the answer is "not signed in", it tells the session. On a
/// phone it also carries the session ([SessionAdapter]); a browser does that by itself.
///
/// While the app is too old for its server ([TooOld]), it sends nothing: a request ends as a cancelled one at once.

final class DioProvider extends $FunctionalProvider<Dio, Dio, Dio>
    with $Provider<Dio> {
  /// The one HTTP client. It logs nothing.
  ///
  /// It notes the session in which each request is sent. When the answer is "not signed in", it tells the session. On a
  /// phone it also carries the session ([SessionAdapter]); a browser does that by itself.
  ///
  /// While the app is too old for its server ([TooOld]), it sends nothing: a request ends as a cancelled one at once.
  DioProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dioProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dioHash();

  @$internal
  @override
  $ProviderElement<Dio> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Dio create(Ref ref) {
    return dio(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Dio value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Dio>(value),
    );
  }
}

String _$dioHash() => r'f42ffec01fb1a3eb149366ee9d789ad28ed5e13d';

/// The client made from api/openapi.yaml. A call throws a [RequestFailure].

@ProviderFor(api)
final apiProvider = ApiProvider._();

/// The client made from api/openapi.yaml. A call throws a [RequestFailure].

final class ApiProvider
    extends $FunctionalProvider<HomeganizrApi, HomeganizrApi, HomeganizrApi>
    with $Provider<HomeganizrApi> {
  /// The client made from api/openapi.yaml. A call throws a [RequestFailure].
  ApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'apiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$apiHash();

  @$internal
  @override
  $ProviderElement<HomeganizrApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  HomeganizrApi create(Ref ref) {
    return api(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(HomeganizrApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<HomeganizrApi>(value),
    );
  }
}

String _$apiHash() => r'11a806ab6375f091b404a27ab249193e20c573dc';
