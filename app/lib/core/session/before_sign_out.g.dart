// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'before_sign_out.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(signOutJobs)
final signOutJobsProvider = SignOutJobsProvider._();

final class SignOutJobsProvider
    extends $FunctionalProvider<SignOutJobs, SignOutJobs, SignOutJobs>
    with $Provider<SignOutJobs> {
  SignOutJobsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'signOutJobsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$signOutJobsHash();

  @$internal
  @override
  $ProviderElement<SignOutJobs> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SignOutJobs create(Ref ref) {
    return signOutJobs(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SignOutJobs value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SignOutJobs>(value),
    );
  }
}

String _$signOutJobsHash() => r'2f781e17bbfd41e66a53bf9f9466972a9e74aee2';
