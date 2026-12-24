// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The one place that knows who is signed in. The browser keeps the session cookie; this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// What cluster 2 adds here is listed in app/README.md, "Session and live connection".

@ProviderFor(Session)
final sessionProvider = SessionProvider._();

/// The one place that knows who is signed in. The browser keeps the session cookie; this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// What cluster 2 adds here is listed in app/README.md, "Session and live connection".
final class SessionProvider extends $NotifierProvider<Session, SessionState> {
  /// The one place that knows who is signed in. The browser keeps the session cookie; this code never sees it.
  ///
  /// Two rules decide what reaches the state:
  ///
  /// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
  /// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
  ///   whatever the order in which they arrive.
  ///
  /// What cluster 2 adds here is listed in app/README.md, "Session and live connection".
  SessionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sessionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sessionHash();

  @$internal
  @override
  Session create() => Session();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SessionState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SessionState>(value),
    );
  }
}

String _$sessionHash() => r'6059a56f7f4e093c8aee84c2e39cd69cd29376a4';

/// The one place that knows who is signed in. The browser keeps the session cookie; this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// What cluster 2 adds here is listed in app/README.md, "Session and live connection".

abstract class _$Session extends $Notifier<SessionState> {
  SessionState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SessionState, SessionState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SessionState, SessionState>,
              SessionState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The member who is signed in, with their household. Null when nobody is.

@ProviderFor(me)
final meProvider = MeProvider._();

/// The member who is signed in, with their household. Null when nobody is.

final class MeProvider extends $FunctionalProvider<Me?, Me?, Me?>
    with $Provider<Me?> {
  /// The member who is signed in, with their household. Null when nobody is.
  MeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'meProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$meHash();

  @$internal
  @override
  $ProviderElement<Me?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Me? create(Ref ref) {
    return me(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Me? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Me?>(value),
    );
  }
}

String _$meHash() => r'c271c9460e273d77af50fa3acc02fe3080922661';
