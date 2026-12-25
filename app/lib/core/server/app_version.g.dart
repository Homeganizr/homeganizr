// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_version.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The version that the app tells the server, such as "1.2.3". Null when it is not known: the app then says nothing,
/// and no server refuses it.
///
/// On a phone, `readDevice` puts the version of the installed app here. In a browser it is the release that this build
/// was made from. Never ask `package_info_plus` there: it reads a file of the server, so an old page would give the
/// version of the new server.

@ProviderFor(appVersion)
final appVersionProvider = AppVersionProvider._();

/// The version that the app tells the server, such as "1.2.3". Null when it is not known: the app then says nothing,
/// and no server refuses it.
///
/// On a phone, `readDevice` puts the version of the installed app here. In a browser it is the release that this build
/// was made from. Never ask `package_info_plus` there: it reads a file of the server, so an old page would give the
/// version of the new server.

final class AppVersionProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  /// The version that the app tells the server, such as "1.2.3". Null when it is not known: the app then says nothing,
  /// and no server refuses it.
  ///
  /// On a phone, `readDevice` puts the version of the installed app here. In a browser it is the release that this build
  /// was made from. Never ask `package_info_plus` there: it reads a file of the server, so an old page would give the
  /// version of the new server.
  AppVersionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appVersionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appVersionHash();

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    return appVersion(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$appVersionHash() => r'dd64de85b6873628221a289017c5076a333d026d';

/// Whether this app is too old for its server. While this is not null, the app shows nothing but `TooOldScreen`
/// (shell/too_old.dart), and the client sends nothing (core/api/api.dart).
///
/// It is held in memory only. It ends when the server changes, or when the app starts again.

@ProviderFor(TooOld)
final tooOldProvider = TooOldProvider._();

/// Whether this app is too old for its server. While this is not null, the app shows nothing but `TooOldScreen`
/// (shell/too_old.dart), and the client sends nothing (core/api/api.dart).
///
/// It is held in memory only. It ends when the server changes, or when the app starts again.
final class TooOldProvider extends $NotifierProvider<TooOld, AppTooOld?> {
  /// Whether this app is too old for its server. While this is not null, the app shows nothing but `TooOldScreen`
  /// (shell/too_old.dart), and the client sends nothing (core/api/api.dart).
  ///
  /// It is held in memory only. It ends when the server changes, or when the app starts again.
  TooOldProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tooOldProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tooOldHash();

  @$internal
  @override
  TooOld create() => TooOld();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppTooOld? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppTooOld?>(value),
    );
  }
}

String _$tooOldHash() => r'7bbcf77aa19a695f7e30b8ea13c2c3d28cd6c193';

/// Whether this app is too old for its server. While this is not null, the app shows nothing but `TooOldScreen`
/// (shell/too_old.dart), and the client sends nothing (core/api/api.dart).
///
/// It is held in memory only. It ends when the server changes, or when the app starts again.

abstract class _$TooOld extends $Notifier<AppTooOld?> {
  AppTooOld? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AppTooOld?, AppTooOld?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AppTooOld?, AppTooOld?>,
              AppTooOld?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
