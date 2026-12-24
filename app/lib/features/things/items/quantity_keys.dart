import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../say.dart';
import 'counting.dart';

/// The number of a counted item between its "−" and "+" keys. Enter held down on a key goes on counting. The screen
/// must hold a `CountNote`.
class QuantityKeys extends ConsumerStatefulWidget {
  const QuantityKeys({super.key, required this.itemId, required this.name, required this.quantity, this.ignore});

  final String itemId;
  final String name;

  /// From [shownQuantity].
  final int quantity;

  /// Whether a press is to be ignored just now.
  final bool Function()? ignore;

  @override
  ConsumerState<QuantityKeys> createState() => _QuantityKeysState();
}

class _QuantityKeysState extends ConsumerState<QuantityKeys> {
  late final Counting _counting;
  final _fewer = FocusNode(debugLabel: 'one fewer');
  final _more = FocusNode(debugLabel: 'one more');
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _counting = ref.read(countingProvider.notifier);
    _fewer.addListener(_onFocus);
    _more.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(QuantityKeys old) {
    super.didUpdateWidget(old);
    if (old.itemId != widget.itemId) _counting.hold(old.itemId, held: false);
  }

  @override
  void dispose() {
    // A row that goes while its key is held hears no release: the run ends here, so that it is still sent.
    _listen(false);
    _fewer.dispose();
    _more.dispose();
    super.dispose();
  }

  void _onFocus() => _listen(_fewer.hasFocus || _more.hasFocus);

  void _listen(bool listen) {
    if (listen == _listening) return;
    _listening = listen;
    if (listen) return HardwareKeyboard.instance.addHandler(_onKey);
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (_counting.isOpen) _counting.hold(widget.itemId, held: false);
  }

  /// A key of the app counts a press once, however long it is held. Here it repeats, as in a browser.
  bool _onKey(KeyEvent event) {
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return false;
    if (event is KeyUpEvent) _counting.hold(widget.itemId, held: false);
    if (event is KeyRepeatEvent) {
      _counting.hold(widget.itemId, held: true);
      _press(_more.hasFocus ? 1 : -1);
    }
    return false;
  }

  void _press(int by) {
    if (widget.ignore?.call() ?? false) return;
    final next = _counting.press(widget.itemId, name: widget.name, quantity: widget.quantity, by: by);
    if (next == null) return;
    say(context, context.l10n.itemsCounted(name: widget.name, quantity: ref.read(formatProvider).number(next)));
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final quantity = widget.quantity;
    ArcadeButton key(int by, FocusNode node, String id, String sign, String label) => ArcadeButton(
      id: '$id.${widget.itemId}',
      label: sign,
      semanticLabel: label,
      size: ButtonSize.sm,
      square: true,
      focusNode: node,
      // At the end of the range the key keeps the focus and does nothing.
      busy: by < 0 ? quantity <= 0 : quantity >= quantityLimit,
      onPressed: () => _press(by),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'quantity.${widget.itemId}',
      label: texts.itemsQuantityOf(name: widget.name),
      child: Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            key(-1, _fewer, 'fewer', '−', texts.itemsFewer(name: widget.name)),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 26),
              child: ArcadeText(
                ref.watch(formatProvider).number(quantity),
                style: context.type.text(ArcadeType.fsBody, bold: true, tabular: true),
                textAlign: TextAlign.center,
              ),
            ),
            key(1, _more, 'more', '+', texts.itemsMore(name: widget.name)),
          ],
        ),
      ),
    );
  }
}
