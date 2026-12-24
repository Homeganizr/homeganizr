// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'closed_branches.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The places whose inside is folded away in the tree. They stay folded until the session ends or the page is loaded
/// again.

@ProviderFor(ClosedBranches)
final closedBranchesProvider = ClosedBranchesProvider._();

/// The places whose inside is folded away in the tree. They stay folded until the session ends or the page is loaded
/// again.
final class ClosedBranchesProvider
    extends $NotifierProvider<ClosedBranches, Set<String>> {
  /// The places whose inside is folded away in the tree. They stay folded until the session ends or the page is loaded
  /// again.
  ClosedBranchesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'closedBranchesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$closedBranchesHash();

  @$internal
  @override
  ClosedBranches create() => ClosedBranches();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$closedBranchesHash() => r'0d6e53420a6f916f3c9b5f09fe785aeae85c273b';

/// The places whose inside is folded away in the tree. They stay folded until the session ends or the page is loaded
/// again.

abstract class _$ClosedBranches extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
