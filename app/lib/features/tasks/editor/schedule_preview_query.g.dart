// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_preview_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The schedule of the form in plain words, for the task [taskId], or for a new one.
///
/// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
/// stopped typing. The last answer or refusal stays meanwhile.

@ProviderFor(PlainSchedule)
final plainScheduleProvider = PlainScheduleFamily._();

/// The schedule of the form in plain words, for the task [taskId], or for a new one.
///
/// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
/// stopped typing. The last answer or refusal stays meanwhile.
final class PlainScheduleProvider
    extends $NotifierProvider<PlainSchedule, Answer<PlainWords>> {
  /// The schedule of the form in plain words, for the task [taskId], or for a new one.
  ///
  /// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
  /// stopped typing. The last answer or refusal stays meanwhile.
  PlainScheduleProvider._({
    required PlainScheduleFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'plainScheduleProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$plainScheduleHash();

  @override
  String toString() {
    return r'plainScheduleProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PlainSchedule create() => PlainSchedule();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<PlainWords> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<PlainWords>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PlainScheduleProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$plainScheduleHash() => r'6a721c9e60641fdc3091f6d3f87b0f18590ab84f';

/// The schedule of the form in plain words, for the task [taskId], or for a new one.
///
/// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
/// stopped typing. The last answer or refusal stays meanwhile.

final class PlainScheduleFamily extends $Family
    with
        $ClassFamilyOverride<
          PlainSchedule,
          Answer<PlainWords>,
          Answer<PlainWords>,
          Answer<PlainWords>,
          String?
        > {
  PlainScheduleFamily._()
    : super(
        retry: null,
        name: r'plainScheduleProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The schedule of the form in plain words, for the task [taskId], or for a new one.
  ///
  /// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
  /// stopped typing. The last answer or refusal stays meanwhile.

  PlainScheduleProvider call(String? taskId) =>
      PlainScheduleProvider._(argument: taskId, from: this);

  @override
  String toString() => r'plainScheduleProvider';
}

/// The schedule of the form in plain words, for the task [taskId], or for a new one.
///
/// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
/// stopped typing. The last answer or refusal stays meanwhile.

abstract class _$PlainSchedule extends $Notifier<Answer<PlainWords>> {
  late final _$args = ref.$arg as String?;
  String? get taskId => _$args;

  Answer<PlainWords> build(String? taskId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<PlainWords>, Answer<PlainWords>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<PlainWords>, Answer<PlainWords>>,
              Answer<PlainWords>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
