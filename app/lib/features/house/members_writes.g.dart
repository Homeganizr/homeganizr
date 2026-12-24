// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'members_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(membersWrites)
final membersWritesProvider = MembersWritesProvider._();

final class MembersWritesProvider
    extends $FunctionalProvider<MembersWrites, MembersWrites, MembersWrites>
    with $Provider<MembersWrites> {
  MembersWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'membersWritesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$membersWritesHash();

  @$internal
  @override
  $ProviderElement<MembersWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  MembersWrites create(Ref ref) {
    return membersWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MembersWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MembersWrites>(value),
    );
  }
}

String _$membersWritesHash() => r'ebf8c376f4b96188fee3482642d669b52ce41e01';
