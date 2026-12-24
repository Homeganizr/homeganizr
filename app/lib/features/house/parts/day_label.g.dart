// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'day_label.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(dayLabel)
final dayLabelProvider = DayLabelProvider._();

final class DayLabelProvider
    extends $FunctionalProvider<DayLabel, DayLabel, DayLabel>
    with $Provider<DayLabel> {
  DayLabelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dayLabelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dayLabelHash();

  @$internal
  @override
  $ProviderElement<DayLabel> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DayLabel create(Ref ref) {
    return dayLabel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DayLabel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DayLabel>(value),
    );
  }
}

String _$dayLabelHash() => r'd93647bf17af9bab8a331cd9036dc18308782d55';
