import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'agent_queries.dart';
import 'agent_section.dart';
import 'parts/day_label.dart';
import 'parts/keep_focus.dart';
import 'parts/list_read.dart';

/// The member's own tokens. One that still works has a "Revoke" key; one that ended has a plain tag and no key. Nothing
/// here counts the tokens that ended.
class AgentTokensSection extends ConsumerStatefulWidget {
  const AgentTokensSection({super.key});

  @override
  ConsumerState<AgentTokensSection> createState() => _AgentTokensSectionState();
}

class _AgentTokensSectionState extends ConsumerState<AgentTokensSection> {
  final _place = FocusPlace.placeNode('your tokens');

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return AgentSection(
      id: 'agent-tokens',
      title: texts.agentsTokensTitle,
      place: _place,
      children: [
        ListRead(
          id: 'agent-tokens',
          answer: ref.watch(agentTokenListProvider),
          loading: texts.agentsTokensLoading,
          failed: texts.agentsTokensLoadFailed,
          retry: texts.agentsTokensRetry,
          onRetry: () => ref.read(agentTokenListProvider.notifier).tryAgain(),
          place: _place,
          builder: (context, tokens) => tokens.value.isEmpty
              ? ArcadeText(texts.agentsTokensEmpty, style: context.type.body)
              : RowList(
                  children: [
                    for (final token in tokens.value)
                      _TokenRow(key: ValueKey(token.id), token: token, day: ref.watch(dayLabelProvider)),
                  ],
                ),
        ),
      ],
    );
  }
}

class _TokenRow extends StatelessWidget {
  const _TokenRow({super.key, required this.token, required this.day});

  final AgentToken token;
  final DayLabel day;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final active = token.state == AgentTokenState.active;
    final count = token.tools.length;
    final access = switch (token.access) {
      AgentAccess.read => texts.agentsTokensRead,
      AgentAccess.readWrite => texts.agentsTokensReadWrite,
      _ => null,
    };
    final tools = texts.agentsTokensToolCount(count: count);
    return ArcadeRow(
      id: 'token.${token.id}',
      name: token.name,
      tags: [
        if (token.state == AgentTokenState.revoked) Tag(texts.agentsTokensRevoked, tint: TagTint.dim),
        if (token.state == AgentTokenState.expired) Tag(texts.agentsTokensExpired, tint: TagTint.dim),
      ],
      lines: [
        access == null ? tools : texts.agentsTokensSummary(access: access, tools: tools),
        ?switch (token.state) {
          AgentTokenState.active => texts.agentsTokensGoodUntil(date: day.short(token.expiresAt)),
          AgentTokenState.expired => texts.agentsTokensRanOut(date: day.short(token.expiresAt)),
          AgentTokenState.revoked => texts.agentsTokensStoppedOn(date: day.short(token.revokedAt ?? token.expiresAt)),
          _ => null,
        },
        switch (token.lastUsedAt) {
          final used? => texts.agentsTokensLastUsed(date: day.short(used)),
          null => texts.agentsTokensNotUsed,
        },
      ],
      keys: [
        if (active)
          ArcadeButton(
            id: 'token.revoke.${token.id}',
            label: texts.agentsTokensRevokeKey,
            semanticLabel: texts.agentsTokensRevokeName(name: token.name),
            variant: ButtonVariant.discard,
            size: ButtonSize.sm,
            onPressed: () {},
          ),
      ],
    );
  }
}
