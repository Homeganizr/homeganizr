import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import 'agent_queries.dart';
import 'agent_section.dart';
import 'agent_writes.dart';
import 'parts/announcer.dart';
import 'parts/day_label.dart';
import 'parts/keep_focus.dart';
import 'parts/list_read.dart';

/// The member's own tokens. One that still works has a "Revoke" key; one that ended has a plain tag and no key. Nothing
/// here counts the tokens that ended.
class AgentTokensSection extends ConsumerStatefulWidget {
  const AgentTokensSection({super.key, required this.announcer});

  final Announcer announcer;

  @override
  ConsumerState<AgentTokensSection> createState() => _AgentTokensSectionState();
}

class _AgentTokensSectionState extends ConsumerState<AgentTokensSection> {
  final _place = FocusPlace.placeNode('your tokens');

  /// The "Revoke" keys, by token.
  final _keys = <String, FocusNode>{};

  /// The token whose dialog is open.
  String? _asking;

  /// The token that stopped working while the keyboard was on its key or its dialog was open, and the tokens that had a
  /// key then.
  ({String id, List<String> order})? _lost;

  @override
  void dispose() {
    _place.dispose();
    for (final node in _keys.values) {
      node.dispose();
    }
    super.dispose();
  }

  static List<String> _active(Answer<AgentTokens>? tokens) => [
    for (final token in tokens?.data?.value ?? const <AgentToken>[])
      if (token.state == AgentTokenState.active) token.id,
  ];

  void _onList(Answer<AgentTokens>? before, Answer<AgentTokens> after) {
    final order = _active(before);
    final left = _active(after).toSet();
    for (final id in order) {
      final node = _keys[id];
      final hadKeyboard = node != null && node.enclosingScope?.focusedChild == node;
      if (!left.contains(id) && (hadKeyboard || _asking == id)) _lost = (id: id, order: order);
    }
    _moveOn();
  }

  /// The keyboard goes to the next token's key, else to the one before, else to this part of the panel.
  void _moveOn() {
    final lost = _lost;
    // An open dialog has the keyboard. It is moved when the dialog has closed.
    if (lost == null || _asking != null) return;
    _lost = null;
    final left = _active(ref.read(agentTokenListProvider)).toSet();
    final at = lost.order.indexOf(lost.id);
    final near = [...lost.order.skip(at + 1), ...lost.order.take(at).toList().reversed];
    final next = near.where(left.contains).firstOrNull;
    moveKeyboard(next == null ? _place : _nodeOf(next), scope: _place);
  }

  FocusNode _nodeOf(String id) => _keys[id] ??= FocusNode(debugLabel: 'revoke');

  /// [key] is the context of the token's own key: when the token stops working in another window, the key goes and the
  /// dialog closes with it.
  Future<void> _revoke(BuildContext key, AgentToken token) async {
    if (_asking != null) return;
    _asking = token.id;
    final texts = context.l10n;
    final revoked = await confirmWrite(
      key,
      id: 'token.revoke',
      barLabel: texts.agentsTokensRevokeBar,
      title: texts.agentsTokensRevokeTitle(name: token.name),
      text: texts.agentsTokensRevokeText,
      keepLabel: texts.agentsTokensKeepKey,
      confirmLabel: texts.agentsTokensRevokeConfirmKey,
      failedText: texts.agentsTokensNoteFailed,
      send: () => ref.read(agentWritesProvider).revoke(token.id),
    );
    _asking = null;
    if (!mounted) return;
    if (revoked) widget.announcer.say(texts.agentsTokensRevokedSaid(name: token.name));
    _moveOn();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    ref.listen(agentTokenListProvider, _onList);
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
                      _TokenRow(
                        key: ValueKey(token.id),
                        token: token,
                        day: ref.watch(dayLabelProvider),
                        node: _nodeOf(token.id),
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
