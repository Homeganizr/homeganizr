// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'language.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The language of every text on screen, and of what the server is asked for.
///
/// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
/// signs in, the session calls [choose] with the language of their account.

@ProviderFor(CurrentLanguage)
final currentLanguageProvider = CurrentLanguageProvider._();

/// The language of every text on screen, and of what the server is asked for.
///
/// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
/// signs in, the session calls [choose] with the language of their account.
final class CurrentLanguageProvider
    extends $NotifierProvider<CurrentLanguage, Locale> {
  /// The language of every text on screen, and of what the server is asked for.
  ///
  /// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
  /// signs in, the session calls [choose] with the language of their account.
  CurrentLanguageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentLanguageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentLanguageHash();

  @$internal
  @override
  CurrentLanguage create() => CurrentLanguage();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Locale value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Locale>(value),
    );
  }
}

String _$currentLanguageHash() => r'3d6e08f4740f8506a30bf2568f1b77d5da3bebbb';

/// The language of every text on screen, and of what the server is asked for.
///
/// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
/// signs in, the session calls [choose] with the language of their account.

abstract class _$CurrentLanguage extends $Notifier<Locale> {
  Locale build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Locale, Locale>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Locale, Locale>,
              Locale,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
