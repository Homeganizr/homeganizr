// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'window.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(watchWindow)
final watchWindowProvider = WatchWindowProvider._();

final class WatchWindowProvider
    extends $FunctionalProvider<WatchWindow, WatchWindow, WatchWindow>
    with $Provider<WatchWindow> {
  WatchWindowProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'watchWindowProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$watchWindowHash();

  @$internal
  @override
  $ProviderElement<WatchWindow> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WatchWindow create(Ref ref) {
    return watchWindow(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WatchWindow value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WatchWindow>(value),
    );
  }
}

String _$watchWindowHash() => r'37c8edcf677d5b619d16c27dd822413efd412cba';

/// Whether the system stops the app while it is in the background, and lets its connections die without a word: on a
/// phone. A test of the browser's behavior replaces it.

@ProviderFor(stopsInBackground)
final stopsInBackgroundProvider = StopsInBackgroundProvider._();

/// Whether the system stops the app while it is in the background, and lets its connections die without a word: on a
/// phone. A test of the browser's behavior replaces it.

final class StopsInBackgroundProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether the system stops the app while it is in the background, and lets its connections die without a word: on a
  /// phone. A test of the browser's behavior replaces it.
  StopsInBackgroundProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'stopsInBackgroundProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$stopsInBackgroundHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return stopsInBackground(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$stopsInBackgroundHash() => r'8f52ba5757ca5dc4332152783013e99f0064bcdf';

@ProviderFor(browserPage)
final browserPageProvider = BrowserPageProvider._();

final class BrowserPageProvider
    extends $FunctionalProvider<BrowserPage, BrowserPage, BrowserPage>
    with $Provider<BrowserPage> {
  BrowserPageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'browserPageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$browserPageHash();

  @$internal
  @override
  $ProviderElement<BrowserPage> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  BrowserPage create(Ref ref) {
    return browserPage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BrowserPage value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BrowserPage>(value),
    );
  }
}

String _$browserPageHash() => r'151b63f6decfecb4b7ef98cb1e5541da533d2b08';
