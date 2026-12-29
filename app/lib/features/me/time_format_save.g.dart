// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'time_format_save.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TimeFormatSave)
final timeFormatSaveProvider = TimeFormatSaveProvider._();

final class TimeFormatSaveProvider
    extends $NotifierProvider<TimeFormatSave, TimeFormatSaveState> {
  TimeFormatSaveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'timeFormatSaveProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$timeFormatSaveHash();

  @$internal
  @override
  TimeFormatSave create() => TimeFormatSave();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TimeFormatSaveState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TimeFormatSaveState>(value),
    );
  }
}

String _$timeFormatSaveHash() => r'4512202c34476e546a557729edbcd234bb377298';

abstract class _$TimeFormatSave extends $Notifier<TimeFormatSaveState> {
  TimeFormatSaveState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TimeFormatSaveState, TimeFormatSaveState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TimeFormatSaveState, TimeFormatSaveState>,
              TimeFormatSaveState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
