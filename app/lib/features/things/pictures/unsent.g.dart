// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'unsent.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the note at the top of every screen says. It belongs to the session: the next member is told nothing of it.

@ProviderFor(Unsent)
final unsentProvider = UnsentProvider._();

/// What the note at the top of every screen says. It belongs to the session: the next member is told nothing of it.
final class UnsentProvider extends $NotifierProvider<Unsent, UnsentPicture?> {
  /// What the note at the top of every screen says. It belongs to the session: the next member is told nothing of it.
  UnsentProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'unsentProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$unsentHash();

  @$internal
  @override
  Unsent create() => Unsent();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UnsentPicture? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UnsentPicture?>(value),
    );
  }
}

String _$unsentHash() => r'a1f60c99b9c5b388435ae5252072e87c16473685';

/// What the note at the top of every screen says. It belongs to the session: the next member is told nothing of it.

abstract class _$Unsent extends $Notifier<UnsentPicture?> {
  UnsentPicture? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<UnsentPicture?, UnsentPicture?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<UnsentPicture?, UnsentPicture?>,
              UnsentPicture?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
