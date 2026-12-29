import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/api/minimum_version.dart';
import 'core/build_flags.dart';
import 'core/l10n/l10n.dart';
import 'core/l10n/language.dart';
import 'core/live/live.dart';
import 'core/reminders/reminders.dart';
import 'core/routing/router.dart';
import 'design/design.dart';
import 'shell/route_change.dart';
import 'shell/system_back.dart';
import 'shell/too_old.dart';

/// The clock and the signs of the system stand on a dark page, also when the phone itself is light.
const _onDark = SystemUiOverlayStyle(
  statusBarBrightness: Brightness.dark,
  statusBarIconBrightness: Brightness.light,
  systemNavigationBarIconBrightness: Brightness.light,
);

class HomeganizrApp extends ConsumerWidget {
  const HomeganizrApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!opensOnComponentSheet) {
      ref
        ..watch(minimumVersionProvider)
        ..watch(liveUpdatesProvider)
        ..watch(remindersProvider);
    }
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Homeganizr',
      debugShowCheckedModeBanner: false,
      theme: arcadeTheme(),
      locale: ref.watch(currentLanguageProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
      onNavigationNotification: (told) => tellSystemBack(router, told),
      builder: (context, child) => AnnotatedRegion(
        value: _onDark,
        child: TooOldGate(
          router: router,
          child: RouteChange(
            router: router,
            child: EdgeSwipe(router: router, child: child!),
          ),
        ),
      ),
    );
  }
}
