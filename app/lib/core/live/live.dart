import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../device/device.dart';
import '../device/server_clock.dart';
import '../device/window.dart';
import '../l10n/language.dart';
import '../query/query_hub.dart';
import '../server/app_version.dart';
import '../server/server_feature.dart';
import '../server/server_health.dart';
import '../server/server_origin.dart';
import '../session/session.dart';
import 'live_connection.dart';
import 'live_event.dart';
import 'live_socket.dart';
import 'new_version.dart';

part 'live.g.dart';

@Riverpod(keepAlive: true)
OpenLiveSocket liveSocket(Ref ref) {
  final record = ref.watch(serverRecordProvider);
  return openLiveSocket(
    ref.watch(serverOriginProvider) ?? '',
    version: ref.watch(appVersionProvider),
    cookies: (address) => record.carriedTo(address).header,
  );
}

/// Keeps what is on screen current while somebody is signed in: the live connection, and the return of the window to
/// the front. `HomeganizrApp` starts it. No screen needs it.
///
/// A phone sleeps in the background: its clocks stand still and its socket dies without a word. So on the way back the
/// time is set right, the household's day turns, and the connection opens again.
///
/// An app that is too old for its server ([TooOld]) has no connection, and the return of the window changes nothing.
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
      WSEmailChangeChanged() => LiveEvent.emailChange,
      WSMeUpdated() => LiveEvent.me,
      WSHello() || WSSessionEnded() || WSMessageUnknown() => null,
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
        ref.read(serverHealthProvider.notifier).heard(version);
      default:
    }
  }

  bool isTooOld() => ref.read(tooOldProvider) != null || ref.read(serverTooOldProvider) != null;

  void follow(SessionState state) {
    final epoch = state is SignedIn && !isTooOld() ? state.epoch : null;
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
        session.connected();
        queries.connected(first: first);
      },
      onFailedTry: () => unawaited(session.refresh()),
    );
  }

  ref.listen(currentLanguageProvider, (_, _) => queries.languageChanged());
  ref.listen(sessionProvider, (_, state) => follow(state), fireImmediately: true);
  ref.listen(tooOldProvider, (_, _) => follow(ref.read(sessionProvider)));
  ref.listen(serverTooOldProvider, (before, now) {
    follow(ref.read(sessionProvider));
    if (before == null || now != null) return;
    // The server was upgraded. What was held back is asked now: the question about the session, and every read. The
    // first connection would leave out a read that got nothing, as one that the server has refused.
    if (ref.read(sessionProvider) is SessionUnknown) unawaited(session.refresh());
    queries.connected(first: false);
  });
  final time = ref.read(deviceTimeProvider);
  final stops = ref.read(stopsInBackgroundProvider);
  final window = AppLifecycleListener(
    onHide: stops ? time.away : null,
    onShow: () {
      if (stops) {
        time.back();
      }
      if (isTooOld()) return;
      if (stops) {
        ref.read(serverClockProvider).onHeard?.call();
        connection?.wake();
      }
      session.windowShown();
      queries.windowShown();
    },
  );
  ref.onDispose(() {
    connection?.close();
    window.dispose();
  });
}
