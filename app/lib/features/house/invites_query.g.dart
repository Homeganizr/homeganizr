// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'invites_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The invites that wait for an answer. Only the household's owner may ask for them: watch this for the owner only,
/// because to watch it is to ask.

@ProviderFor(WaitingInvites)
final waitingInvitesProvider = WaitingInvitesProvider._();

/// The invites that wait for an answer. Only the household's owner may ask for them: watch this for the owner only,
/// because to watch it is to ask.
final class WaitingInvitesProvider
    extends $NotifierProvider<WaitingInvites, Answer<List<Invite>>> {
  /// The invites that wait for an answer. Only the household's owner may ask for them: watch this for the owner only,
  /// because to watch it is to ask.
  WaitingInvitesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'waitingInvitesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$waitingInvitesHash();

  @$internal
  @override
  WaitingInvites create() => WaitingInvites();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<List<Invite>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<List<Invite>>>(value),
    );
  }
}

String _$waitingInvitesHash() => r'b46137a59b19c87017b51a3bc3adf6e81102788e';

/// The invites that wait for an answer. Only the household's owner may ask for them: watch this for the owner only,
/// because to watch it is to ask.

abstract class _$WaitingInvites extends $Notifier<Answer<List<Invite>>> {
  Answer<List<Invite>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<List<Invite>>, Answer<List<Invite>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<List<Invite>>, Answer<List<Invite>>>,
              Answer<List<Invite>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
