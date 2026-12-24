import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'agent_queries.dart';
import 'agent_tokens.dart';
import 'new_token_form.dart';
import 'parts/announcer.dart';

/// What agent access is, where the household's limits are, the member's own tokens, and "New token".
class AgentsPanel extends ConsumerStatefulWidget {
  const AgentsPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<AgentsPanel> createState() => _AgentsPanelState();
}

class _AgentsPanelState extends ConsumerState<AgentsPanel> {
  final _announcer = Announcer();

  @override
  void dispose() {
    _announcer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final off = ref.watch(agentLimitsStateProvider.select((answer) => answer.data?.enabled == false));
    return Panel(
      id: 'agents',
      number: widget.number,
      title: texts.agentsTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ArcadeSpace.s4,
            children: [
              for (final line in [texts.agentsHint, texts.agentsLimitsIn, if (off) texts.agentsLimitsOffLine])
                ArcadeText(line, style: context.type.bodyDim),
            ],
          ),
          AgentTokensSection(announcer: _announcer),
          NewTokenForm(announcer: _announcer),
          AnnouncerRegion(_announcer, id: 'agents'),
        ],
      ),
    );
  }
}
