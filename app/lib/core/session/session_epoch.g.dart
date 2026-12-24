// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_epoch.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(sessionEpoch)
final sessionEpochProvider = SessionEpochProvider._();

final class SessionEpochProvider
    extends $FunctionalProvider<SessionEpoch, SessionEpoch, SessionEpoch>
    with $Provider<SessionEpoch> {
  SessionEpochProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sessionEpochProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sessionEpochHash();

  @$internal
  @override
  $ProviderElement<SessionEpoch> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SessionEpoch create(Ref ref) {
    return sessionEpoch(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SessionEpoch value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SessionEpoch>(value),
    );
  }
}

String _$sessionEpochHash() => r'59625c0fbdfed9a3ef35e6abdad9f6bad16e3309';
