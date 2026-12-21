import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/core_providers.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/widgets/focusable_card.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/profiles_view_model.dart';

/// *"Who's watching?"* screen listing profiles from Firestore with D-Pad,
/// keyboard, mouse and touch support.
class ProfilePickerView extends ConsumerStatefulWidget {
  const ProfilePickerView({super.key});

  @override
  ConsumerState<ProfilePickerView> createState() => _ProfilePickerViewState();
}

class _ProfilePickerViewState extends ConsumerState<ProfilePickerView> {
  final FocusNode _firstProfileFocusNode = FocusNode(
    debugLabel: 'FirstProfileTile',
  );
  bool _didFocusFirstProfile = false;
  bool _rememberAsDefault = false;

  @override
  void dispose() {
    _firstProfileFocusNode.dispose();
    super.dispose();
  }

  void _ensureFirstProfileFocused() {
    if (_didFocusFirstProfile) return;
    _didFocusFirstProfile = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstProfileFocusNode.canRequestFocus) {
        _firstProfileFocusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final profilesAsync = ref.watch(profilesProvider);
    final defaultProfileId = ref
        .watch(defaultProfileIdViewModelProvider)
        .asData
        ?.value;
    final version = ref.watch(appVersionProvider).asData?.value ?? '';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        actions: [
          TextButton.icon(
            onPressed: () {
              unawaited(ref.read(authViewModelProvider.notifier).signOut());
            },
            icon: const Icon(Icons.logout_rounded),
            label: Text(l10n.signOutButton),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.whoIsWatchingTitle,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      Flexible(
                        child: profilesAsync.when(
                          loading: () => const CircularProgressIndicator(),
                          error: (error, _) => Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.genericError(error.toString()),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 16),
                              FilledButton.tonal(
                                onPressed: () =>
                                    ref.invalidate(profilesProvider),
                                child: Text(l10n.retry),
                              ),
                            ],
                          ),
                          data: (profiles) {
                            if (profiles.isEmpty) {
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    l10n.noProfilesTitle,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    l10n.noProfilesSubtitle,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton.tonal(
                                    onPressed: () =>
                                        ref.invalidate(profilesProvider),
                                    child: Text(l10n.retry),
                                  ),
                                ],
                              );
                            }

                            _ensureFirstProfileFocused();
                            return SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Wrap(
                                    spacing: 20,
                                    runSpacing: 20,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      for (var i = 0; i < profiles.length; i++)
                                        _ProfileTile(
                                          profile: profiles[i],
                                          isDefault:
                                              profiles[i].id != null &&
                                              profiles[i].id ==
                                                  defaultProfileId,
                                          focusNode: i == 0
                                              ? _firstProfileFocusNode
                                              : null,
                                          autofocus: i == 0,
                                          onSelect: () {
                                            unawaited(
                                              ref
                                                  .read(
                                                    activeProfileViewModelProvider
                                                        .notifier,
                                                  )
                                                  .selectProfile(
                                                    profiles[i],
                                                    setAsDefault:
                                                        _rememberAsDefault,
                                                  ),
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 24),
                                  FilterChip(
                                    avatar: Icon(
                                      _rememberAsDefault
                                          ? Icons.star_rounded
                                          : Icons.star_outline_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      l10n.rememberDefaultProfileOption,
                                    ),
                                    selected: _rememberAsDefault,
                                    onSelected: (selected) {
                                      setState(
                                        () => _rememberAsDefault = selected,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (version.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  version,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.profile,
    required this.isDefault,
    this.focusNode,
    required this.autofocus,
    required this.onSelect,
  });

  final Profile profile;
  final bool isDefault;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final initial = profile.name.isNotEmpty
        ? profile.name.characters.first.toUpperCase()
        : '?';
    final hasValidAvatar =
        profile.avatarUrl.startsWith('http://') ||
        profile.avatarUrl.startsWith('https://');

    return SizedBox(
      width: 168,
      child: FocusableCard(
        focusNode: focusNode,
        autofocus: autofocus,
        onPressed: onSelect,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 44,
              backgroundColor: theme.colorScheme.primaryContainer,
              backgroundImage: hasValidAvatar
                  ? CachedNetworkImageProvider(profile.avatarUrl)
                  : null,
              child: hasValidAvatar
                  ? null
                  : Text(
                      initial,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            Text(
              profile.name,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            if (profile.isKid) ...[
              const SizedBox(height: 6),
              Chip(
                label: Text(l10n.kidBadge),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
            ],
            if (isDefault) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.star_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      l10n.defaultProfileBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
