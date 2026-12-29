// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_change_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The change of email that waits for its link, if there is one. A link runs out without a message, so it is read again
/// whenever the window comes back to the front.

@ProviderFor(MyEmailChange)
final myEmailChangeProvider = MyEmailChangeProvider._();

/// The change of email that waits for its link, if there is one. A link runs out without a message, so it is read again
/// whenever the window comes back to the front.
final class MyEmailChangeProvider
    extends $NotifierProvider<MyEmailChange, Answer<EmailChangeState>> {
  /// The change of email that waits for its link, if there is one. A link runs out without a message, so it is read again
  /// whenever the window comes back to the front.
  MyEmailChangeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'myEmailChangeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$myEmailChangeHash();

  @$internal
  @override
  MyEmailChange create() => MyEmailChange();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<EmailChangeState> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<EmailChangeState>>(value),
    );
  }
}

String _$myEmailChangeHash() => r'28f63eebad8c7cf4446da6b0e054500973f17b35';

/// The change of email that waits for its link, if there is one. A link runs out without a message, so it is read again
/// whenever the window comes back to the front.

abstract class _$MyEmailChange extends $Notifier<Answer<EmailChangeState>> {
  Answer<EmailChangeState> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Answer<EmailChangeState>, Answer<EmailChangeState>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<EmailChangeState>, Answer<EmailChangeState>>,
              Answer<EmailChangeState>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
