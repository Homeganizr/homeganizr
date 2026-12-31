// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'two_step_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(twoStepWrites)
final twoStepWritesProvider = TwoStepWritesProvider._();

final class TwoStepWritesProvider
    extends $FunctionalProvider<TwoStepWrites, TwoStepWrites, TwoStepWrites>
    with $Provider<TwoStepWrites> {
  TwoStepWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'twoStepWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$twoStepWritesHash();

  @$internal
  @override
  $ProviderElement<TwoStepWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TwoStepWrites create(Ref ref) {
    return twoStepWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TwoStepWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TwoStepWrites>(value),
    );
  }
}

String _$twoStepWritesHash() => r'13dcc5bb553900932afda40b1db4997e052c8823';
