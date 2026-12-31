// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'two_step_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether the member has two-step sign-in on, and how many recovery codes are left. Never a secret.

@ProviderFor(MyTwoStep)
final myTwoStepProvider = MyTwoStepProvider._();

/// Whether the member has two-step sign-in on, and how many recovery codes are left. Never a secret.
final class MyTwoStepProvider
    extends $NotifierProvider<MyTwoStep, Answer<TwoStep>> {
  /// Whether the member has two-step sign-in on, and how many recovery codes are left. Never a secret.
  MyTwoStepProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'myTwoStepProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$myTwoStepHash();

  @$internal
  @override
  MyTwoStep create() => MyTwoStep();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<TwoStep> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<TwoStep>>(value),
    );
  }
}

String _$myTwoStepHash() => r'c6de8270b8244d2864055431f183a74033380772';

/// Whether the member has two-step sign-in on, and how many recovery codes are left. Never a secret.

abstract class _$MyTwoStep extends $Notifier<Answer<TwoStep>> {
  Answer<TwoStep> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<TwoStep>, Answer<TwoStep>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<TwoStep>, Answer<TwoStep>>,
              Answer<TwoStep>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
