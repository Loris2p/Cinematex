import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/app_update_service.dart';
import '../../../../data/services/core_providers.dart';
import '../../../../data/services/playback_preferences.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/theme/locale_view_model.dart';
import '../../../core/theme/theme_view_model.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../../profiles/view_models/profiles_view_model.dart';

/// Complete Settings screen: active profile, 5 visual themes, FR/EN language,
/// HDR/SDR mode, local Freebox FTP config, sign-out and TMDB/Apache-2.0 credits.
class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _prefixController = TextEditingController();
  bool _ftpInitialized = false;

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _prefixController.dispose();
    super.dispose();
  }

  void _syncFtpControllers(FtpConfig config) {
    if (_ftpInitialized) return;
    _ftpInitialized = true;
    _hostController.text = config.host;
    _portController.text = config.port.toString();
    _prefixController.text = config.pathPrefix;
  }

  Future<void> _saveFtpConfig() async {
    final l10n = AppLocalizations.of(context);
    final host = _hostController.text.trim().isEmpty
        ? FtpConfig.defaultHost
        : _hostController.text.trim();
    final port =
        int.tryParse(_portController.text.trim()) ?? FtpConfig.defaultPort;
    final prefix = _prefixController.text.trim();

    await ref
        .read(ftpConfigViewModelProvider.notifier)
        .updateConfig(FtpConfig(host: host, port: port, pathPrefix: prefix));

    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.ftpSavedSnack),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final activeProfile = ref
        .watch(activeProfileViewModelProvider)
        .asData
        ?.value;
    final profiles =
        ref.watch(profilesProvider).asData?.value ?? const <Profile>[];
    final defaultProfileId = ref
        .watch(defaultProfileIdViewModelProvider)
        .asData
        ?.value;
    final activePreset =
        ref.watch(themePresetViewModelProvider).asData?.value ??
        AppThemePreset.blue;
    final activeLocale = ref.watch(localeViewModelProvider).asData?.value;
    final activeHdrMode =
        ref.watch(hdrModeViewModelProvider).asData?.value ??
        HdrDisplayMode.auto;
    final ftpConfig = ref.watch(ftpConfigViewModelProvider).asData?.value;
    final version = ref.watch(appVersionProvider).asData?.value ?? '';
    final updateAsync = ref.watch(appUpdateViewModelProvider);
    if (ftpConfig != null) {
      _syncFtpControllers(ftpConfig);
    }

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
        if (activeProfile != null || profiles.isNotEmpty)
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                if (activeProfile != null && profiles.isNotEmpty)
                  const Divider(height: 1),
                if (profiles.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.defaultProfileSectionTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            ChoiceChip(
                              label: Text(l10n.defaultProfileAskEveryTime),
                              selected: defaultProfileId == null,
                              onSelected: (_) {
                                unawaited(
                                  ref
                                      .read(
                                        defaultProfileIdViewModelProvider
                                            .notifier,
                                      )
                                      .setDefaultProfileId(null),
                                );
                              },
                            ),
                            for (final profile in profiles)
                              if (profile.id != null && profile.id!.isNotEmpty)
                                ChoiceChip(
                                  label: Text(profile.name),
                                  selected: profile.id == defaultProfileId,
                                  onSelected: (_) {
                                    unawaited(
                                      ref
                                          .read(
                                            defaultProfileIdViewModelProvider
                                                .notifier,
                                          )
                                          .setDefaultProfileId(profile.id),
                                    );
                                  },
                                ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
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
                        avatar: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: preset.accentColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                        ),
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
                const Divider(height: 28),
                Text(
                  l10n.languageSectionTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.languageSystem),
                      selected: activeLocale == null,
                      onSelected: (_) {
                        unawaited(
                          ref
                              .read(localeViewModelProvider.notifier)
                              .setLocale(null),
                        );
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.languageFrench),
                      selected: activeLocale?.languageCode == 'fr',
                      onSelected: (_) {
                        unawaited(
                          ref
                              .read(localeViewModelProvider.notifier)
                              .setLocale(const Locale('fr')),
                        );
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.languageEnglish),
                      selected: activeLocale?.languageCode == 'en',
                      onSelected: (_) {
                        unawaited(
                          ref
                              .read(localeViewModelProvider.notifier)
                              .setLocale(const Locale('en')),
                        );
                      },
                    ),
                  ],
                ),
                const Divider(height: 28),
                Text(
                  l10n.hdrModeTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final mode in HdrDisplayMode.values)
                      ChoiceChip(
                        label: Text(_hdrLabel(mode, l10n)),
                        selected: mode == activeHdrMode,
                        onSelected: (_) {
                          unawaited(
                            ref
                                .read(hdrModeViewModelProvider.notifier)
                                .setMode(mode),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.ftpSectionTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.ftpAnonymousHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 260,
                      child: TvTextField(
                        controller: _hostController,
                        decoration: InputDecoration(
                          labelText: l10n.ftpHostLabel,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TvTextField(
                        controller: _portController,
                        keyboardType: TextInputType.number,
                        inputKind: TvTextInputKind.number,
                        decoration: InputDecoration(
                          labelText: l10n.ftpPortLabel,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      child: TvTextField(
                        controller: _prefixController,
                        decoration: InputDecoration(
                          labelText: l10n.ftpPrefixLabel,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () => unawaited(_saveFtpConfig()),
                  icon: const Icon(Icons.save_outlined),
                  label: Text(l10n.saveButton),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: Text(l10n.signOutButton),
            onTap: () {
              unawaited(ref.read(authViewModelProvider.notifier).signOut());
            },
          ),
        ),
        const SizedBox(height: 16),
        _AppVersionCard(
          version: version,
          updateAsync: updateAsync,
          onRecheck: () {
            unawaited(ref.read(appUpdateViewModelProvider.notifier).recheck());
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.creditsSectionTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.creditsTmdbAttribution,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.creditsLicense,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (version.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${l10n.appTitle} $version',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _presetLabel(AppThemePreset preset, AppLocalizations l10n) {
    return switch (preset) {
      AppThemePreset.blue => l10n.themeColorBlue,
      AppThemePreset.red => l10n.themeColorRed,
      AppThemePreset.amber => l10n.themeColorAmber,
      AppThemePreset.mint => l10n.themeColorMint,
      AppThemePreset.purple => l10n.themeColorPurple,
      AppThemePreset.white => l10n.themeColorWhite,
    };
  }

  static String _hdrLabel(HdrDisplayMode mode, AppLocalizations l10n) {
    return switch (mode) {
      HdrDisplayMode.auto => l10n.hdrModeAuto,
      HdrDisplayMode.forceSdr => l10n.hdrModeForceSdr,
      HdrDisplayMode.hdr => l10n.hdrModeHdr,
    };
  }
}

class _AppVersionCard extends StatelessWidget {
  const _AppVersionCard({
    required this.version,
    required this.updateAsync,
    required this.onRecheck,
  });

  final String version;
  final AsyncValue<AppUpdateCheckResult?> updateAsync;
  final VoidCallback onRecheck;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isLoading = updateAsync.isLoading;
    final result = updateAsync.asData?.value;

    final (
      IconData statusIcon,
      Color statusColor,
      String statusText,
    ) = switch (result?.severity) {
      AppUpdateSeverity.upToDate => (
        Icons.check_circle_outline_rounded,
        theme.colorScheme.primary,
        l10n.updateUpToDate,
      ),
      AppUpdateSeverity.optional => (
        Icons.new_releases_rounded,
        theme.colorScheme.primary,
        l10n.updateAvailableStatus(formatDisplayVersion(result!.latestVersion)),
      ),
      AppUpdateSeverity.required => (
        Icons.system_update_rounded,
        theme.colorScheme.error,
        l10n.updateAvailableStatus(formatDisplayVersion(result!.latestVersion)),
      ),
      null => (
        Icons.info_outline_rounded,
        theme.colorScheme.onSurfaceVariant,
        l10n.updateUnavailableStatus,
      ),
    };

    final notes = result?.hasUpdate == true ? result?.notes?.trim() : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.updateSectionTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (version.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${l10n.appTitle} $version',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: isLoading ? null : onRecheck,
                  icon: isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(l10n.updateCheckButton),
                ),
              ],
            ),
            if (!isLoading) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(statusIcon, size: 18, color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      statusText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  notes,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
