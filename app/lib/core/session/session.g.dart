// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The one place that knows who is signed in. The browser, or on a phone the [ServerRecord], keeps the session cookie;
/// this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// A language that the member chose here, and that the server has not confirmed, lies over every copy. The first copy
/// that shows the same language confirms it.

@ProviderFor(Session)
final sessionProvider = SessionProvider._();

/// The one place that knows who is signed in. The browser, or on a phone the [ServerRecord], keeps the session cookie;
/// this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// A language that the member chose here, and that the server has not confirmed, lies over every copy. The first copy
/// that shows the same language confirms it.
final class SessionProvider extends $NotifierProvider<Session, SessionState> {
  /// The one place that knows who is signed in. The browser, or on a phone the [ServerRecord], keeps the session cookie;
  /// this code never sees it.
  ///
  /// Two rules decide what reaches the state:
  ///
  /// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
  /// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
  ///   whatever the order in which they arrive.
  ///
  /// A language that the member chose here, and that the server has not confirmed, lies over every copy. The first copy
  /// that shows the same language confirms it.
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

String _$sessionHash() => r'74c721b1adb49de204fdb2654c944f442ffe11b0';

/// The one place that knows who is signed in. The browser, or on a phone the [ServerRecord], keeps the session cookie;
/// this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// A language that the member chose here, and that the server has not confirmed, lies over every copy. The first copy
/// that shows the same language confirms it.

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

/// The number of the session of the member who is signed in, or null. A kept provider with anything of a member in it
/// watches this, and so starts empty in each session.

@ProviderFor(sessionNumber)
final sessionNumberProvider = SessionNumberProvider._();

/// The number of the session of the member who is signed in, or null. A kept provider with anything of a member in it
/// watches this, and so starts empty in each session.

final class SessionNumberProvider extends $FunctionalProvider<int?, int?, int?>
    with $Provider<int?> {
  /// The number of the session of the member who is signed in, or null. A kept provider with anything of a member in it
  /// watches this, and so starts empty in each session.
  SessionNumberProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sessionNumberProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sessionNumberHash();

  @$internal
  @override
  $ProviderElement<int?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  int? create(Ref ref) {
    return sessionNumber(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$sessionNumberHash() => r'b6582a36207a29b3fd80b3f325d608c032af1be6';
