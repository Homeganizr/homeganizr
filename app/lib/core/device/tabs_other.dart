import 'tabs.dart';

/// An app on a phone has one window.
TabLine openTabLine(void Function(Object? message) listen) => const _NoLine();

class _NoLine implements TabLine {
  const _NoLine();

  @override
  void post(Map<String, Object?> message) {}

  @override
  void close() {}
}
