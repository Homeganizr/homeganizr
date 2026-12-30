import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/household/agent_limits.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'agent_setup_hint.dart';
import 'agent_tokens.dart';
import 'new_token_form.dart';

/// What agent access is, where the household's limits are, the member's own tokens, and "New token".
class AgentsPanel extends ConsumerWidget {
  const AgentsPanel({super.key, required this.number});

  final int number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final off = ref.watch(agentLimitsStateProvider.select((answer) => answer.data?.enabled == false));
    return Panel(
      id: 'agents',
      number: number,
      title: texts.agentsTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ArcadeSpace.s4,
            children: [
              ArcadeText(texts.agentsHint, style: context.type.bodyDim),
              ArcadeText.rich(
                TextSpan(
                  children: richText(texts.agentsLimitsIn, {
                    'house': (children) => TextLink.span(
                      context,
                      TextSpan(children: children).toPlainText(),
                      id: 'agents.house',
                      url: '/house',
                      onPressed: () => context.go('/house'),
                    ),
                  }),
                ),
                style: context.type.bodyDim,
              ),
              if (off) ArcadeText(texts.agentsLimitsOffLine, style: context.type.bodyDim),
              const AgentSetupHint(id: 'agents.setup'),
            ],
          ),
          const AgentTokensSection(),
          const NewTokenForm(),
        ],
      ),
    );
  }
}
