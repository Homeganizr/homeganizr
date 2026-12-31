import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/day_label.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/agent_section.dart';
import '../../shell/list_read.dart';
import 'agent_tokens_query.dart';
import 'row_end_keys.dart';
import 'token_writes.dart';

/// The member's own tokens. One that still works has a "Revoke" key; one that ended has a plain tag and no key. Nothing
/// here counts the tokens that ended.
class AgentTokensSection extends ConsumerStatefulWidget {
  const AgentTokensSection({super.key});

  @override
  ConsumerState<AgentTokensSection> createState() => _AgentTokensSectionState();
}

class _AgentTokensSectionState extends ConsumerState<AgentTokensSection> {
  late final _keys = RowEndKeys('your tokens', () => _active(ref.read(agentTokenListProvider)));

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  static List<String> _active(Answer<AgentTokens>? tokens) => [
    for (final token in tokens?.data?.value ?? const <AgentToken>[])
      if (token.state == AgentTokenState.active) token.id,
  ];

  /// [key] is the context of the token's own key: when the token stops working in another window, the key goes and the
  /// dialog closes with it.
  Future<void> _revoke(BuildContext key, AgentToken token) async {
    final texts = context.l10n;
    final revoked = await _keys.ask(
      token.id,
      () => confirmWrite(
        key,
        id: 'token.revoke',
        barLabel: texts.agentsTokensRevokeBar,
        title: texts.agentsTokensRevokeTitle(name: token.name),
        text: texts.agentsTokensRevokeText,
        keepLabel: texts.agentsTokensKeepKey,
        confirmLabel: texts.agentsTokensRevokeConfirmKey,
        failedText: texts.agentsTokensNoteFailed,
        send: () => ref.read(tokenWritesProvider).revoke(token.id),
      ),
    );
    if (revoked == null || !mounted) return;
    if (revoked) announce(texts.agentsTokensRevokedSaid(name: token.name));
    _keys.moveOn();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    ref.listen(agentTokenListProvider, (before, _) => _keys.changed(_active(before)));
    return AgentSection(
      id: 'agent-tokens',
      title: texts.agentsTokensTitle,
      place: _keys.place,
      children: [
        ListRead(
          id: 'agent-tokens',
          answer: ref.watch(agentTokenListProvider),
          loading: texts.agentsTokensLoading,
          failed: texts.agentsTokensLoadFailed,
          retry: texts.agentsTokensRetry,
          onRetry: () => ref.read(agentTokenListProvider.notifier).tryAgain(),
          place: _keys.place,
          builder: (context, tokens) => tokens.value.isEmpty
              ? ArcadeText(texts.agentsTokensEmpty, style: context.type.body)
              : RowList(
                  children: [
                    for (final token in tokens.value)
                      _TokenRow(
                        key: ValueKey(token.id),
                        token: token,
                        day: ref.watch(dayLabelProvider),
                        node: _keys.node(token.id),
                        onRevoke: (key) => unawaited(_revoke(key, token)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _TokenRow extends StatelessWidget {
  const _TokenRow({super.key, required this.token, required this.day, required this.node, required this.onRevoke});

  final AgentToken token;
  final DayLabel day;
  final FocusNode node;

  /// Gets the context of the "Revoke" key.
  final ValueChanged<BuildContext> onRevoke;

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
          Builder(
            builder: (context) => ArcadeButton(
              id: 'token.revoke.${token.id}',
              label: texts.agentsTokensRevokeKey,
              semanticLabel: texts.agentsTokensRevokeName(name: token.name),
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              focusNode: node,
              onPressed: () => onRevoke(context),
            ),
          ),
      ],
    );
  }
}
