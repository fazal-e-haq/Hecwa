import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'core/router/app_router.dart';
import 'core/services/voice_launcher_service.dart';
import 'core/state/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/web_preview_shell.dart';

/// Root Hecwa application widget.
/// Supports Light & Dark clinical emerald themes (IBM Plex Sans),
/// live RTL/LTR directionality, and global Bara Text elderly font scaling.
class HecwaApp extends ConsumerWidget {
  const HecwaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final settings = ref.watch(appSettingsProvider);
    ref.watch(syncCoordinatorProvider);
    ref.watch(voiceLauncherProvider);

    return MaterialApp.router(
      title: 'Hecwa — Health care with AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(isRtl: settings.language.isRtl),
      darkTheme: AppTheme.dark(isRtl: settings.language.isRtl),
      themeMode: settings.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 260),
      themeAnimationCurve: Curves.easeOutCubic,
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en'),
        Locale('ur'),
        Locale('ps'),
        Locale('hi'),
      ],
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return Directionality(
          textDirection: settings.language.textDirection,
          child: MediaQuery(
            data: mediaQuery.copyWith(
              textScaler: TextScaler.linear(settings.textScaleFactor),
            ),
            child: kIsWeb
                ? WebPreviewShell(child: child ?? const SizedBox.shrink())
                : child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
