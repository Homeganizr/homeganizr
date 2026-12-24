// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_end.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Empties Flutter's image cache when the session ends or changes member: the pictures of a home may not be there for
/// whoever comes next. What shows a picture reads this once.

@ProviderFor(pictureCache)
final pictureCacheProvider = PictureCacheProvider._();

/// Empties Flutter's image cache when the session ends or changes member: the pictures of a home may not be there for
/// whoever comes next. What shows a picture reads this once.

final class PictureCacheProvider extends $FunctionalProvider<void, void, void>
    with $Provider<void> {
  /// Empties Flutter's image cache when the session ends or changes member: the pictures of a home may not be there for
  /// whoever comes next. What shows a picture reads this once.
  PictureCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pictureCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pictureCacheHash();

  @$internal
  @override
  $ProviderElement<void> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void create(Ref ref) {
    return pictureCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$pictureCacheHash() => r'f091dcb0dd5fd23ed00630ff9441ae5cafcb16b4';
