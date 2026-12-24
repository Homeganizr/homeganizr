import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../l10n/language.dart';
import '../query/query_hub.dart';
import '../session/session.dart';
import 'live_connection.dart';
import 'live_event.dart';
import 'live_socket.dart';
import 'new_version.dart';

part 'live.g.dart';

@Riverpod(keepAlive: true)
OpenLiveSocket liveSocket(Ref ref) => openLiveSocket;

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.
@Riverpod(keepAlive: true)
void liveUpdates(Ref ref) {
  final queries = ref.watch(queryHubProvider);
  final session = ref.watch(sessionProvider.notifier);
  LiveConnection? connection;
  int? connectedIn;
  var checking = false;

  void hear(WSMessage message) {
    // Exhaustive: a message that the contract adds does not compile until it has its place here.
    final event = switch (message) {
      WSPlacesChanged() => LiveEvent.places,
      WSItemsChanged() => LiveEvent.items,
      WSTasksChanged() => LiveEvent.tasks,
      WSMembersChanged() => LiveEvent.members,
      WSInvitesChanged() => LiveEvent.invites,
      WSHouseholdChanged() => LiveEvent.household,
      WSAgentSettingsChanged() => LiveEvent.agentSettings,
      WSAgentTokensChanged() => LiveEvent.agentTokens,
      WSDevicesChanged() => LiveEvent.devices,
      WSHello() || WSMeUpdated() || WSSessionEnded() || WSMessageUnknown() => null,
    };
    if (event != null) queries.event(event);
    switch (message) {
      case WSHouseholdChanged():
        unawaited(session.refresh());
      case WSMeUpdated(:final me):
        session.updated(me);
      case WSSessionEnded():
        if (checking) return;
        checking = true;
        final asked = connection;
        unawaited(
          session.ended().then((goesOn) {
            checking = false;
            if (goesOn && identical(asked, connection)) asked?.reconnect();
          }),
        );
      case WSHello(:final version):
        ref.read(newVersionProvider.notifier).heard(version);
      default:
    }
  }

  void follow(SessionState state) {
    final epoch = state is SignedIn ? state.epoch : null;
    if (epoch == connectedIn) return;
    connection?.close();
    connection = null;
    connectedIn = epoch;
    if (epoch == null) return;
    connection = LiveConnection(
      openSocket: ref.read(liveSocketProvider),
      onMessage: hear,
      onReady: ({required first}) {
        unawaited(session.refresh());
        queries.connected(first: first);
      },
      onFailedTry: () => unawaited(session.refresh()),
    );
  }

  ref.listen(currentLanguageProvider, (_, _) => queries.languageChanged());
  ref.listen(sessionProvider, (_, state) => follow(state), fireImmediately: true);
  final window = AppLifecycleListener(
    onShow: () {
      session.windowShown();
      queries.windowShown();
    },
  );
  ref.onDispose(() {
    connection?.close();
    window.dispose();
  });
}
