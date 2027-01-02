// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_update.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The version of the app that the server recommends, while this app is older and the member has not put its note away.
/// Null otherwise, and always in a browser: the server brings the web app with it.
///
/// It blocks nothing. An app that is too old to work with the server at all is a [TooOld].

@ProviderFor(AppUpdate)
final appUpdateProvider = AppUpdateProvider._();

/// The version of the app that the server recommends, while this app is older and the member has not put its note away.
/// Null otherwise, and always in a browser: the server brings the web app with it.
///
/// It blocks nothing. An app that is too old to work with the server at all is a [TooOld].
final class AppUpdateProvider extends $NotifierProvider<AppUpdate, String?> {
  /// The version of the app that the server recommends, while this app is older and the member has not put its note away.
  /// Null otherwise, and always in a browser: the server brings the web app with it.
  ///
  /// It blocks nothing. An app that is too old to work with the server at all is a [TooOld].
  AppUpdateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appUpdateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appUpdateHash();

  @$internal
  @override
  AppUpdate create() => AppUpdate();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$appUpdateHash() => r'd877b7e92858213a63e1697d169fc553082cf624';

/// The version of the app that the server recommends, while this app is older and the member has not put its note away.
/// Null otherwise, and always in a browser: the server brings the web app with it.
///
/// It blocks nothing. An app that is too old to work with the server at all is a [TooOld].

abstract class _$AppUpdate extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
