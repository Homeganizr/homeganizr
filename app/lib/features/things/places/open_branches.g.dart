// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'open_branches.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The places whose inside is shown in the tree. Every branch starts folded. What a member opens stays open until the
/// session ends or the page is loaded again.

@ProviderFor(OpenBranches)
final openBranchesProvider = OpenBranchesProvider._();

/// The places whose inside is shown in the tree. Every branch starts folded. What a member opens stays open until the
/// session ends or the page is loaded again.
final class OpenBranchesProvider
    extends $NotifierProvider<OpenBranches, Set<String>> {
  /// The places whose inside is shown in the tree. Every branch starts folded. What a member opens stays open until the
  /// session ends or the page is loaded again.
  OpenBranchesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'openBranchesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$openBranchesHash();

  @$internal
  @override
  OpenBranches create() => OpenBranches();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$openBranchesHash() => r'9e9e4dd256c92389222f1d0f81a64633db2d7af8';

/// The places whose inside is shown in the tree. Every branch starts folded. What a member opens stays open until the
/// session ends or the page is loaded again.

abstract class _$OpenBranches extends $Notifier<Set<String>> {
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
