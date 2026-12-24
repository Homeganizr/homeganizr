import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../design/design.dart';
import 'pictures.dart';
import 'session_end.dart';

const _noPicture = 'M3 5h10v8H3zM5 3h6v2H5zM5 7v4h6V7z';

/// The small picture at the start of a row, or a drawing in its place. The name stands next to it, so it says nothing
/// to a screen reader. It loads when it comes near the screen.
class Thumb extends ConsumerWidget {
  const Thumb({super.key, this.picture});

  final Picture? picture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(pictureCacheProvider);
    final colors = context.colors;
    final none = Center(
      child: CustomPaint(
        size: const Size.square(20),
        painter: SvgPathPainter(_noPicture, colors.textFaint, evenOdd: true),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: 48,
        height: 48,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.surfaceWell,
          border: Border.all(color: colors.borderLine, width: 2),
          borderRadius: BorderRadius.circular(ArcadeRadius.sm),
        ),
        child: switch (picture) {
          final picture? => _NearScreen(
            child: Image(
              image: storedPicture(picture, large: false),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => none,
            ),
          ),
          null => none,
        },
      ),
    );
  }
}

/// Builds [child] once it is less than [_margin] away from the window, and keeps it.
class _NearScreen extends StatefulWidget {
  const _NearScreen({required this.child});

  final Widget child;

  @override
  State<_NearScreen> createState() => _NearScreenState();
}

class _NearScreenState extends State<_NearScreen> {
  static const _margin = 600.0;

  ScrollPosition? _position;
  bool _near = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_look);
    _position = Scrollable.maybeOf(context)?.position;
    if (!_near) _position?.addListener(_look);
  }

  void _look() {
    if (!mounted || _near) return;
    final position = _position;
    final box = context.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (position != null && viewport != null && box is RenderBox && position.hasContentDimensions) {
      final top = viewport.getOffsetToReveal(box, 0).offset;
      final from = position.pixels - _margin;
      final to = position.pixels + position.viewportDimension + _margin;
      if (top > to || top + box.size.height < from) return;
    }
    position?.removeListener(_look);
    setState(() => _near = true);
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The rows above may have changed too: where this one stands is known after the layout.
    if (!_near) WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    return _near ? widget.child : const SizedBox.expand();
  }
}
