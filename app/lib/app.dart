import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/build_flags.dart';
import 'core/l10n/l10n.dart';
import 'core/l10n/language.dart';
import 'core/live/live.dart';
import 'core/routing/router.dart';
import 'design/design.dart';
import 'shell/route_change.dart';

class HomeganizrApp extends ConsumerWidget {
  const HomeganizrApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!opensOnComponentSheet) ref.watch(liveUpdatesProvider);
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Homeganizr',
      debugShowCheckedModeBanner: false,
      theme: arcadeTheme(),
      locale: ref.watch(currentLanguageProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
      builder: (context, child) => RouteChange(router: router, child: child!),
    );
  }
}
