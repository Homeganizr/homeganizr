import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/face.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';

/// A small white sign at the right end of a field that does something with its value: it opens the calendar, or empties
/// the search. It lies flat in the well, as the ones that a browser draws. A finger has the whole height of the field.
class WellSign extends StatelessWidget {
  const WellSign({
    super.key,
    required this.id,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.width = 46,
    this.iconSize = 16,
    this.busy = false,
    this.keepsFocus = false,
  });

  /// Its name for tests: `button.<id>`.
  final String id;

  /// Read, not drawn.
  final String label;
  final ArcadeIcons icon;
  final double iconSize;
  final VoidCallback? onPressed;

  /// The room that it takes from the text.
  final double width;
  final bool busy;

  /// See [Pressable.keepsFocus].
  final bool keepsFocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final off = busy || onPressed == null;
    return Pressable(
      onPressed: onPressed,
      busy: busy,
      keepsFocus: keepsFocus,
      semantics: (onTap) =>
          SemanticsProperties(identifier: 'button.$id', label: label, button: true, enabled: !off, onTap: onTap),
      builder: (context, state) => SizedBox(
        width: width,
        child: Center(
          child: Face(
            look: FaceLook(face: colors.none, edge: colors.none, edgeWidth: 0),
            ringed: state.focused,
            child: SizedBox.square(
              dimension: 24,
              child: Center(
                child: ArcadeIcon(icon, size: iconSize, color: off ? colors.textOff : colors.textStrong),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
