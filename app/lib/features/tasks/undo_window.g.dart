// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'undo_window.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Done, discard and undo on one screen, for as long as that screen is open.
///
/// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
/// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
/// session.
///
/// ```dart
/// final window = ref.watch(undoWindowProvider(TaskSurface.now));
/// final items = window.over(lists); // what the screen shows, by group
/// ```
///
/// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
/// screen it was asked, or while its row waits.

@ProviderFor(UndoWindow)
final undoWindowProvider = UndoWindowFamily._();

/// Done, discard and undo on one screen, for as long as that screen is open.
///
/// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
/// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
/// session.
///
/// ```dart
/// final window = ref.watch(undoWindowProvider(TaskSurface.now));
/// final items = window.over(lists); // what the screen shows, by group
/// ```
///
/// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
/// screen it was asked, or while its row waits.
final class UndoWindowProvider
    extends $NotifierProvider<UndoWindow, UndoWindowState> {
  /// Done, discard and undo on one screen, for as long as that screen is open.
  ///
  /// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
  /// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
  /// session.
  ///
  /// ```dart
  /// final window = ref.watch(undoWindowProvider(TaskSurface.now));
  /// final items = window.over(lists); // what the screen shows, by group
  /// ```
  ///
  /// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
  /// screen it was asked, or while its row waits.
  UndoWindowProvider._({
    required UndoWindowFamily super.from,
    required TaskSurface super.argument,
  }) : super(
         retry: null,
         name: r'undoWindowProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$undoWindowHash();

  @override
  String toString() {
    return r'undoWindowProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  UndoWindow create() => UndoWindow();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UndoWindowState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UndoWindowState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UndoWindowProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$undoWindowHash() => r'17dcff7d1e93173b80535f45929cc6828779e7d1';

/// Done, discard and undo on one screen, for as long as that screen is open.
///
/// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
/// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
/// session.
///
/// ```dart
/// final window = ref.watch(undoWindowProvider(TaskSurface.now));
/// final items = window.over(lists); // what the screen shows, by group
/// ```
///
/// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
/// screen it was asked, or while its row waits.

final class UndoWindowFamily extends $Family
    with
        $ClassFamilyOverride<
          UndoWindow,
          UndoWindowState,
          UndoWindowState,
          UndoWindowState,
          TaskSurface
        > {
  UndoWindowFamily._()
    : super(
        retry: null,
        name: r'undoWindowProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Done, discard and undo on one screen, for as long as that screen is open.
  ///
  /// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
  /// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
  /// session.
  ///
  /// ```dart
  /// final window = ref.watch(undoWindowProvider(TaskSurface.now));
  /// final items = window.over(lists); // what the screen shows, by group
  /// ```
  ///
  /// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
  /// screen it was asked, or while its row waits.

  UndoWindowProvider call(TaskSurface surface) =>
      UndoWindowProvider._(argument: surface, from: this);

  @override
  String toString() => r'undoWindowProvider';
}

/// Done, discard and undo on one screen, for as long as that screen is open.
///
/// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
/// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
/// session.
///
/// ```dart
/// final window = ref.watch(undoWindowProvider(TaskSurface.now));
/// final items = window.over(lists); // what the screen shows, by group
/// ```
///
/// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
/// screen it was asked, or while its row waits.

abstract class _$UndoWindow extends $Notifier<UndoWindowState> {
  late final _$args = ref.$arg as TaskSurface;
  TaskSurface get surface => _$args;

  UndoWindowState build(TaskSurface surface);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<UndoWindowState, UndoWindowState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<UndoWindowState, UndoWindowState>,
              UndoWindowState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
