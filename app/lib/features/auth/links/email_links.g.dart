// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_links.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(emailLinks)
final emailLinksProvider = EmailLinksProvider._();

final class EmailLinksProvider
    extends $FunctionalProvider<EmailLinks, EmailLinks, EmailLinks>
    with $Provider<EmailLinks> {
  EmailLinksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'emailLinksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$emailLinksHash();

  @$internal
  @override
  $ProviderElement<EmailLinks> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  EmailLinks create(Ref ref) {
    return emailLinks(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EmailLinks value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EmailLinks>(value),
    );
  }
}

String _$emailLinksHash() => r'8ea05080dedcb5924d3f6e57390e66d9c2d1e19d';
