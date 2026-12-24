// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'page_leaving.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(pageLeaving)
final pageLeavingProvider = PageLeavingProvider._();

final class PageLeavingProvider
    extends
        $FunctionalProvider<
          WatchPageLeaving,
          WatchPageLeaving,
          WatchPageLeaving
        >
    with $Provider<WatchPageLeaving> {
  PageLeavingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pageLeavingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pageLeavingHash();

  @$internal
  @override
  $ProviderElement<WatchPageLeaving> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WatchPageLeaving create(Ref ref) {
    return pageLeaving(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WatchPageLeaving value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WatchPageLeaving>(value),
    );
  }
}

String _$pageLeavingHash() => r'c20a5c9516e318353a8165502638ed8cec8b79a5';
