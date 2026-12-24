// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'not_saved.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the last sign-out of this window possibly left unsaved, for the sign-in screen to say. The next sign-in empties
/// it. It stays empty when another member took over the browser.

@ProviderFor(NotSavedKinds)
final notSavedProvider = NotSavedKindsProvider._();

/// What the last sign-out of this window possibly left unsaved, for the sign-in screen to say. The next sign-in empties
/// it. It stays empty when another member took over the browser.
final class NotSavedKindsProvider
    extends $NotifierProvider<NotSavedKinds, Set<NotSaved>> {
  /// What the last sign-out of this window possibly left unsaved, for the sign-in screen to say. The next sign-in empties
  /// it. It stays empty when another member took over the browser.
  NotSavedKindsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'notSavedProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$notSavedKindsHash();

  @$internal
  @override
  NotSavedKinds create() => NotSavedKinds();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<NotSaved> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<NotSaved>>(value),
    );
  }
}

String _$notSavedKindsHash() => r'5d5564eac923f549f62dd2a0044711276afdf9fa';

/// What the last sign-out of this window possibly left unsaved, for the sign-in screen to say. The next sign-in empties
/// it. It stays empty when another member took over the browser.

abstract class _$NotSavedKinds extends $Notifier<Set<NotSaved>> {
  Set<NotSaved> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<NotSaved>, Set<NotSaved>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<NotSaved>, Set<NotSaved>>,
              Set<NotSaved>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
