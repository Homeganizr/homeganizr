import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The keyboard of a radio group, as in a browser: one stop in the Tab order, and arrow keys that move the choice and
/// the focus together, round and round.
class ChoiceKeys {
  final _nodes = <String, FocusNode>{};

  FocusNode nodeOf(String value) => _nodes.putIfAbsent(value, FocusNode.new);

  /// The option that Tab goes to: the chosen one, or the first that can be chosen.
  static String? tabStop(List<String> values, String? chosen) => values.contains(chosen) ? chosen : values.firstOrNull;

  /// [values]: the options that can be chosen, in order.
  KeyEventResult onKey(KeyEvent event, String current, List<String> values, ValueChanged<String> choose) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    if (event is! KeyUpEvent && values.length > 1) {
      final next = values[(values.indexOf(current) + step) % values.length];
      nodeOf(next).requestFocus();
      choose(next);
    }
    return KeyEventResult.handled;
  }

  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
  }
}
