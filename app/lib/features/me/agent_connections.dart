import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/day_label.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../core/server/server_feature.dart';
import '../../design/design.dart';
import '../../shell/agent_section.dart';
import '../../shell/list_read.dart';
import '../../shell/server_too_old_note.dart';
import 'agent_connections_query.dart';
import 'connection_writes.dart';
import 'row_end_keys.dart';

/// The assistants that the member let in, each with an "End access" key.
///
/// The name of an assistant is what it calls itself: it is shown as plain text, and `site` is the only part of a row
/// about it that the server checked.
class AgentConnectionsSection extends ConsumerStatefulWidget {
  const AgentConnectionsSection({super.key});

  @override
  ConsumerState<AgentConnectionsSection> createState() => _AgentConnectionsSectionState();
}

class _AgentConnectionsSectionState extends ConsumerState<AgentConnectionsSection> {
  late final _keys = RowEndKeys('your assistants', () => _ids(ref.read(agentConnectionListProvider)));

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  static List<String> _ids(Answer<AgentConnections>? connections) => [
    for (final connection in connections?.data?.value ?? const <AgentConnection>[]) connection.id,
  ];

  /// [key] is the context of the row's own key: when the access ends in another window, the key goes and the dialog
  /// closes with it.
  Future<void> _end(BuildContext key, AgentConnection connection) async {
    final texts = context.l10n;
    final ended = await _keys.ask(
      connection.id,
      () => confirmWrite(
        key,
        id: 'connection.end',
        barLabel: texts.agentsConnectionsEndKey,
        title: texts.agentsConnectionsEndTitle(name: connection.name),
        text: texts.agentsConnectionsEndText,
        keepLabel: texts.agentsConnectionsKeepKey,
        confirmLabel: texts.agentsConnectionsEndKey,
        failedText: texts.agentsTokensNoteFailed,
        send: () => ref.read(connectionWritesProvider).end(connection.id),
      ),
    );
    if (ended == null || !mounted) return;
    if (ended) announce(texts.agentsConnectionsEndedSaid(name: connection.name));
    _keys.moveOn();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    if (!ref.watch(serverHasProvider(ServerFeature.connectAssistant))) {
      return AgentSection(
        id: 'agent-connections',
        title: texts.agentsConnectionsTitle,
        place: _keys.place,
        children: const [ServerTooOldNote('connections')],
      );
    }
    ref.listen(agentConnectionListProvider, (before, _) => _keys.changed(_ids(before)));
    return AgentSection(
      id: 'agent-connections',
      title: texts.agentsConnectionsTitle,
      place: _keys.place,
      children: [
        ListRead(
          id: 'agent-connections',
          answer: ref.watch(agentConnectionListProvider),
          loading: texts.agentsConnectionsLoading,
          failed: texts.agentsConnectionsLoadFailed,
          retry: texts.agentsTokensRetry,
          onRetry: () => ref.read(agentConnectionListProvider.notifier).tryAgain(),
          place: _keys.place,
          builder: (context, connections) => connections.value.isEmpty
              ? ArcadeText(texts.agentsConnectionsEmpty, style: context.type.body)
              : RowList(
                  children: [
                    for (final connection in connections.value)
                      _ConnectionRow(
                        key: ValueKey(connection.id),
                        connection: connection,
                        day: ref.watch(dayLabelProvider),
                        node: _keys.node(connection.id),
                        onEnd: (key) => unawaited(_end(key, connection)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ConnectionRow extends StatelessWidget {
  const _ConnectionRow({
    super.key,
    required this.connection,
    required this.day,
    required this.node,
    required this.onEnd,
  });

  final AgentConnection connection;
  final DayLabel day;
  final FocusNode node;

  /// Gets the context of the "End access" key.
  final ValueChanged<BuildContext> onEnd;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return ArcadeRow(
      id: 'connection.${connection.id}',
      name: connection.name,
      nameMaxLines: 2,
      lines: [
        switch (connection.site) {
          final site? => texts.agentsConnectionsFrom(site: site),
          null => texts.agentsConnectionsUnchecked,
        },
        ?switch (connection.access) {
          AgentAccess.read => texts.agentsTokensRead,
          AgentAccess.readWrite => texts.agentsTokensReadWrite,
          _ => null,
        },
        texts.agentsConnectionsConnected(date: day.short(connection.createdAt)),
        switch (connection.lastUsedAt) {
          final used? => texts.agentsTokensLastUsed(date: day.short(used)),
          null => texts.agentsTokensNotUsed,
        },
      ],
      keys: [
        Builder(
          builder: (context) => ArcadeButton(
            id: 'connection.end.${connection.id}',
            label: texts.agentsConnectionsEndKey,
            semanticLabel: texts.agentsConnectionsEndName(name: connection.name),
            variant: ButtonVariant.discard,
            size: ButtonSize.sm,
            focusNode: node,
            onPressed: () => onEnd(context),
          ),
        ),
      ],
    );
  }
}
