// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'typed_email.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The email typed at sign-in, which `/forgot-password` starts with. In memory only, never in the address. It goes when
/// a session starts.

@ProviderFor(TypedEmail)
final typedEmailProvider = TypedEmailProvider._();

/// The email typed at sign-in, which `/forgot-password` starts with. In memory only, never in the address. It goes when
/// a session starts.
final class TypedEmailProvider extends $NotifierProvider<TypedEmail, String> {
  /// The email typed at sign-in, which `/forgot-password` starts with. In memory only, never in the address. It goes when
  /// a session starts.
  TypedEmailProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'typedEmailProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$typedEmailHash();

  @$internal
  @override
  TypedEmail create() => TypedEmail();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$typedEmailHash() => r'6b836e7958984008d07914b1e2acd0bfe81ed27a';

/// The email typed at sign-in, which `/forgot-password` starts with. In memory only, never in the address. It goes when
/// a session starts.

abstract class _$TypedEmail extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
