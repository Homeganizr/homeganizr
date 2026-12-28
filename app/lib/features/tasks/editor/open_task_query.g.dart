// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'open_task_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
/// form, and in every field that the member did not change.

@ProviderFor(OpenTask)
final openTaskProvider = OpenTaskFamily._();

/// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
/// form, and in every field that the member did not change.
final class OpenTaskProvider
    extends $NotifierProvider<OpenTask, Answer<TaskDetail>> {
  /// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
  /// form, and in every field that the member did not change.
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

String _$openTaskHash() => r'41189f16476f0d9a97accd69e07abe7bb3d93b5b';

/// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
/// form, and in every field that the member did not change.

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

  /// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
  /// form, and in every field that the member did not change.

  OpenTaskProvider call(String taskId) =>
      OpenTaskProvider._(argument: taskId, from: this);

  @override
  String toString() => r'openTaskProvider';
}

/// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
/// form, and in every field that the member did not change.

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

/// What this window ticked in an [OpenTask] and no read has brought back yet.

@ProviderFor(OpenTaskChanges)
final openTaskChangesProvider = OpenTaskChangesProvider._();

/// What this window ticked in an [OpenTask] and no read has brought back yet.
final class OpenTaskChangesProvider
    extends $NotifierProvider<OpenTaskChanges, List<LaidChange<TaskDetail>>> {
  /// What this window ticked in an [OpenTask] and no read has brought back yet.
  OpenTaskChangesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'openTaskChangesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$openTaskChangesHash();

  @$internal
  @override
  OpenTaskChanges create() => OpenTaskChanges();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LaidChange<TaskDetail>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LaidChange<TaskDetail>>>(value),
    );
  }
}

String _$openTaskChangesHash() => r'b10aee0635482cba21b6cc2d1e3cd9626d85451b';

/// What this window ticked in an [OpenTask] and no read has brought back yet.

abstract class _$OpenTaskChanges
    extends $Notifier<List<LaidChange<TaskDetail>>> {
  List<LaidChange<TaskDetail>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<List<LaidChange<TaskDetail>>, List<LaidChange<TaskDetail>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                List<LaidChange<TaskDetail>>,
                List<LaidChange<TaskDetail>>
              >,
              List<LaidChange<TaskDetail>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
