import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// An item is counted from 0 to this.
const quantityLimit = 9999;

/// The number of a counted item between its "−" and "+" keys.
class QuantityKeys extends ConsumerWidget {
  const QuantityKeys({super.key, required this.itemId, required this.name, required this.quantity, this.onCount});

  final String itemId;
  final String name;
  final int quantity;

  /// Gets 1 or -1 for a press. STAND-IN: nobody gives it until the counting queue is here, and the keys are off.
  final ValueChanged<int>? onCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    ArcadeButton key(int delta, String id, String sign, String label) => ArcadeButton(
      id: '$id.$itemId',
      label: sign,
      semanticLabel: label,
      size: ButtonSize.sm,
      square: true,
      // At the end of the range the key keeps the focus and does nothing.
      busy: delta < 0 ? quantity <= 0 : quantity >= quantityLimit,
      onPressed: onCount == null ? null : () => onCount!(delta),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'quantity.$itemId',
      label: texts.itemsQuantityOf(name: name),
      child: Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            key(-1, 'fewer', '−', texts.itemsFewer(name: name)),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 26),
              child: ArcadeText(
                ref.watch(formatProvider).number(quantity),
                style: context.type.text(ArcadeType.fsBody, bold: true, tabular: true),
                textAlign: TextAlign.center,
              ),
            ),
            key(1, 'more', '+', texts.itemsMore(name: name)),
          ],
        ),
      ),
    );
  }
}
