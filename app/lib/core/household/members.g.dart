// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'members.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The members of the household, the oldest first. Read only: the House screen adds the writes.

@ProviderFor(HouseholdMembers)
final householdMembersProvider = HouseholdMembersProvider._();

/// The members of the household, the oldest first. Read only: the House screen adds the writes.
final class HouseholdMembersProvider
    extends $NotifierProvider<HouseholdMembers, Answer<List<ListedMember>>> {
  /// The members of the household, the oldest first. Read only: the House screen adds the writes.
  HouseholdMembersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'householdMembersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$householdMembersHash();

  @$internal
  @override
  HouseholdMembers create() => HouseholdMembers();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<List<ListedMember>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<List<ListedMember>>>(value),
    );
  }
}

String _$householdMembersHash() => r'a4855c5f933416fc4bff3c5dfbe77af3add60c64';

/// The members of the household, the oldest first. Read only: the House screen adds the writes.

abstract class _$HouseholdMembers
    extends $Notifier<Answer<List<ListedMember>>> {
  Answer<List<ListedMember>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<Answer<List<ListedMember>>, Answer<List<ListedMember>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                Answer<List<ListedMember>>,
                Answer<List<ListedMember>>
              >,
              Answer<List<ListedMember>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
