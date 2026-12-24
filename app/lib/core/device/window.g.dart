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
