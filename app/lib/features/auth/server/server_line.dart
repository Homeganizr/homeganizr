import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/routing/gates.dart';
import '../../../core/server/server_origin.dart';
import '../../../design/design.dart';

/// On a phone, the server where the member is about to sign in, and the way to another one.
class ServerLine extends ConsumerWidget {
  const ServerLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final origin = ref.watch(serverOriginProvider);
    if (origin == null) return const SizedBox.shrink();
    return ArcadeText.rich(
      TextSpan(
        children: [
          TextSpan(text: '${context.l10n.serverCurrent(host: Uri.parse(origin).authority)} '),
          TextLink.span(
            context,
            context.l10n.serverChange,
            id: 'server',
            url: serverPath,
            onPressed: () => context.go(serverPath),
          ),
        ],
      ),
      style: context.type.small,
    );
  }
}
