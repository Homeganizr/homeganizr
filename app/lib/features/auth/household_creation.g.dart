// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household_creation.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether anybody may start a household on this server. Public.

@ProviderFor(HouseholdCreationState)
final householdCreationStateProvider = HouseholdCreationStateProvider._();

/// Whether anybody may start a household on this server. Public.
final class HouseholdCreationStateProvider
    extends
        $NotifierProvider<HouseholdCreationState, Answer<HouseholdCreation>> {
  /// Whether anybody may start a household on this server. Public.
  HouseholdCreationStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'householdCreationStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$householdCreationStateHash();

  @$internal
  @override
  HouseholdCreationState create() => HouseholdCreationState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<HouseholdCreation> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<HouseholdCreation>>(value),
    );
  }
}

String _$householdCreationStateHash() =>
    r'd0471015867c08bcb20dc479e8184b12b2976e40';

/// Whether anybody may start a household on this server. Public.

abstract class _$HouseholdCreationState
    extends $Notifier<Answer<HouseholdCreation>> {
  Answer<HouseholdCreation> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Answer<HouseholdCreation>, Answer<HouseholdCreation>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<HouseholdCreation>, Answer<HouseholdCreation>>,
              Answer<HouseholdCreation>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
