import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/theme/theme_view_model.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../../profiles/view_models/profiles_view_model.dart';

/// Settings screen (profile switch, 5 visual themes & sign-out;
/// language, FTP, HDR & credits expanded in Phase 6).
class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final activeProfile = ref
        .watch(activeProfileViewModelProvider)
        .asData
        ?.value;
    final activePreset =
        ref.watch(themePresetViewModelProvider).asData?.value ??
        AppThemePreset.netflix;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          l10n.navSettings,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 20),
        if (activeProfile != null)
          ListTile(
            leading: const Icon(Icons.person_outline_rounded),
            title: Text(l10n.activeProfileLabel(activeProfile.name)),
            subtitle: activeProfile.isKid ? Text(l10n.kidBadge) : null,
            trailing: FilledButton.tonal(
              onPressed: () {
                unawaited(
                  ref
                      .read(activeProfileViewModelProvider.notifier)
                      .clearProfile(),
                );
              },
              child: Text(l10n.switchProfile),
            ),
          ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.themeSectionTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final preset in AppThemePreset.values)
                    ChoiceChip(
                      label: Text(_presetLabel(preset, l10n)),
                      selected: preset == activePreset,
                      onSelected: (_) {
                        unawaited(
                          ref
                              .read(themePresetViewModelProvider.notifier)
                              .setPreset(preset),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout_rounded),
          title: Text(l10n.signOutButton),
          onTap: () {
            unawaited(ref.read(authViewModelProvider.notifier).signOut());
          },
        ),
      ],
    );
  }

  static String _presetLabel(AppThemePreset preset, AppLocalizations l10n) {
    return switch (preset) {
      AppThemePreset.infuse => l10n.themePresetInfuse,
      AppThemePreset.netflix => l10n.themePresetNetflix,
      AppThemePreset.plex => l10n.themePresetPlex,
      AppThemePreset.mubi => l10n.themePresetMubi,
      AppThemePreset.googleTv => l10n.themePresetGoogleTv,
    };
  }
}
