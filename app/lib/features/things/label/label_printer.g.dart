// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'label_printer.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(labelPrinter)
final labelPrinterProvider = LabelPrinterProvider._();

final class LabelPrinterProvider
    extends $FunctionalProvider<LabelPrinter, LabelPrinter, LabelPrinter>
    with $Provider<LabelPrinter> {
  LabelPrinterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labelPrinterProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labelPrinterHash();

  @$internal
  @override
  $ProviderElement<LabelPrinter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LabelPrinter create(Ref ref) {
    return labelPrinter(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LabelPrinter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LabelPrinter>(value),
    );
  }
}

String _$labelPrinterHash() => r'c927c4fef6fa67a80e91419e4da60ab7b145a28d';
