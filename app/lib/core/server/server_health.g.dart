// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'server_health.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
/// has answered, and when it does not.
///
/// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
/// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
/// question fails, the last answer stays. Every server is also asked again when the live connection names another
/// version than the last answer: it was upgraded meanwhile. A server that is too old for the app has no live connection,
/// so it is asked again when the app comes to the front, and with [askAgain].

@ProviderFor(ServerHealth)
final serverHealthProvider = ServerHealthProvider._();

/// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
/// has answered, and when it does not.
///
/// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
/// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
/// question fails, the last answer stays. Every server is also asked again when the live connection names another
/// version than the last answer: it was upgraded meanwhile. A server that is too old for the app has no live connection,
/// so it is asked again when the app comes to the front, and with [askAgain].
final class ServerHealthProvider
    extends $NotifierProvider<ServerHealth, Health?> {
  /// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
  /// has answered, and when it does not.
  ///
  /// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
  /// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
  /// question fails, the last answer stays. Every server is also asked again when the live connection names another
  /// version than the last answer: it was upgraded meanwhile. A server that is too old for the app has no live connection,
  /// so it is asked again when the app comes to the front, and with [askAgain].
  ServerHealthProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverHealthProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverHealthHash();

  @$internal
  @override
  ServerHealth create() => ServerHealth();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Health? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Health?>(value),
    );
  }
}

String _$serverHealthHash() => r'9e1858e85707118d99d2290c73de40a0b42aa078';

/// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
/// has answered, and when it does not.
///
/// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
/// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
/// question fails, the last answer stays. Every server is also asked again when the live connection names another
/// version than the last answer: it was upgraded meanwhile. A server that is too old for the app has no live connection,
/// so it is asked again when the app comes to the front, and with [askAgain].

abstract class _$ServerHealth extends $Notifier<Health?> {
  Health? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Health?, Health?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Health?, Health?>,
              Health?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Not null when the server is a demo: its household is made up, it sends no email, and at `resetsAt` everything goes
/// back to how it began. Null for every other server, and while the app does not know.

@ProviderFor(demo)
final demoProvider = DemoProvider._();

/// Not null when the server is a demo: its household is made up, it sends no email, and at `resetsAt` everything goes
/// back to how it began. Null for every other server, and while the app does not know.

final class DemoProvider extends $FunctionalProvider<Demo?, Demo?, Demo?>
    with $Provider<Demo?> {
  /// Not null when the server is a demo: its household is made up, it sends no email, and at `resetsAt` everything goes
  /// back to how it began. Null for every other server, and while the app does not know.
  DemoProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'demoProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$demoHash();

  @$internal
  @override
  $ProviderElement<Demo?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Demo? create(Ref ref) {
    return demo(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Demo? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Demo?>(value),
    );
  }
}

String _$demoHash() => r'e9fcfb20dc5f3ee562608b0f9f5e6cdbb66a3ed7';

/// Whether many people share the server's one account. It then refuses what would shut the others out (the operations
/// marked `x-public-demo: refused` in the contract), so the app explains that in the place of the form or the key:
/// `DemoNote`.

@ProviderFor(isPublicDemo)
final isPublicDemoProvider = IsPublicDemoProvider._();

/// Whether many people share the server's one account. It then refuses what would shut the others out (the operations
/// marked `x-public-demo: refused` in the contract), so the app explains that in the place of the form or the key:
/// `DemoNote`.

final class IsPublicDemoProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether many people share the server's one account. It then refuses what would shut the others out (the operations
  /// marked `x-public-demo: refused` in the contract), so the app explains that in the place of the form or the key:
  /// `DemoNote`.
  IsPublicDemoProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isPublicDemoProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isPublicDemoHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return isPublicDemo(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$isPublicDemoHash() => r'58e517f7448d3e4c83d7950cba566fbce582de50';
