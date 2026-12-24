// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'open_task_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
/// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.

@ProviderFor(OpenTask)
final openTaskProvider = OpenTaskFamily._();

/// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
/// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.
final class OpenTaskProvider
    extends $NotifierProvider<OpenTask, Answer<TaskDetail>> {
  /// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
  /// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.
  OpenTaskProvider._({
    required OpenTaskFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'openTaskProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$openTaskHash();

  @override
  String toString() {
    return r'openTaskProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  OpenTask create() => OpenTask();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<TaskDetail> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<TaskDetail>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OpenTaskProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$openTaskHash() => r'0d81ba5eb3d25057b58bda374741800b22562178';

/// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
/// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.

final class OpenTaskFamily extends $Family
    with
        $ClassFamilyOverride<
          OpenTask,
          Answer<TaskDetail>,
          Answer<TaskDetail>,
          Answer<TaskDetail>,
          String
        > {
  OpenTaskFamily._()
    : super(
        retry: null,
        name: r'openTaskProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
  /// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.

  OpenTaskProvider call(String taskId) =>
      OpenTaskProvider._(argument: taskId, from: this);

  @override
  String toString() => r'openTaskProvider';
}

/// The task that is open in the editor. The form starts from the first answer; what later answers bring shows only
/// around the form: the title of the page, the pause, "Done before" and a place that the member did not touch.

abstract class _$OpenTask extends $Notifier<Answer<TaskDetail>> {
  late final _$args = ref.$arg as String;
  String get taskId => _$args;

  Answer<TaskDetail> build(String taskId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<TaskDetail>, Answer<TaskDetail>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<TaskDetail>, Answer<TaskDetail>>,
              Answer<TaskDetail>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
