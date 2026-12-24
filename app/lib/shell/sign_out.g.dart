// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sign_out.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The "Sign out" keys share it: they are busy together, and one note tells of a failure.

@ProviderFor(SignOut)
final signOutProvider = SignOutProvider._();

/// The "Sign out" keys share it: they are busy together, and one note tells of a failure.
final class SignOutProvider extends $NotifierProvider<SignOut, SignOutState> {
  /// The "Sign out" keys share it: they are busy together, and one note tells of a failure.
  SignOutProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'signOutProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$signOutHash();

  @$internal
  @override
  SignOut create() => SignOut();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SignOutState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SignOutState>(value),
    );
  }
}

String _$signOutHash() => r'52a059037b23c62d198b96697156398eb4843a04';

/// The "Sign out" keys share it: they are busy together, and one note tells of a failure.

abstract class _$SignOut extends $Notifier<SignOutState> {
  SignOutState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SignOutState, SignOutState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SignOutState, SignOutState>,
              SignOutState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
