// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tabs.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(tabLine)
final tabLineProvider = TabLineProvider._();

final class TabLineProvider
    extends $FunctionalProvider<OpenTabLine, OpenTabLine, OpenTabLine>
    with $Provider<OpenTabLine> {
  TabLineProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tabLineProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tabLineHash();

  @$internal
  @override
  $ProviderElement<OpenTabLine> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OpenTabLine create(Ref ref) {
    return tabLine(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OpenTabLine value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OpenTabLine>(value),
    );
  }
}

String _$tabLineHash() => r'5ae1f4ea6c55ec1287764f4ff4e0718cb17df319';
