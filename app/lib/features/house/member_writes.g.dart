// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'member_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(memberWrites)
final memberWritesProvider = MemberWritesProvider._();

final class MemberWritesProvider
    extends $FunctionalProvider<MemberWrites, MemberWrites, MemberWrites>
    with $Provider<MemberWrites> {
  MemberWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'memberWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$memberWritesHash();

  @$internal
  @override
  $ProviderElement<MemberWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  MemberWrites create(Ref ref) {
    return memberWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MemberWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MemberWrites>(value),
    );
  }
}

String _$memberWritesHash() => r'e98079dfaa7bff9ddbbf3a8b616dac450370ab00';
