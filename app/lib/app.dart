import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/generated/app_localizations.dart';
import 'routing/app_router.dart';
import 'ui/core/theme/app_theme_preset.dart';
import 'ui/core/theme/locale_view_model.dart';
import 'ui/core/theme/theme_view_model.dart';

/// Root widget of the Cinematex Flutter application.
class CinematexApp extends ConsumerWidget {
  const CinematexApp({super.key, this.locale});

  /// Optional locale override (useful for testing).
  final Locale? locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final activePreset =
        ref.watch(themePresetViewModelProvider).asData?.value ??
        AppThemePreset.netflix;
    final savedLocale = ref.watch(localeViewModelProvider).asData?.value;

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      locale: locale ?? savedLocale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      themeMode: ThemeMode.dark,
      darkTheme: buildCinematexTheme(activePreset),
      routerConfig: router,
    );
  }
}
