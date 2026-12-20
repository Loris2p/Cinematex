import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/services/app_update_service.dart';
import '../data/services/core_providers.dart';
import '../l10n/generated/app_localizations.dart';
import '../ui/core/widgets/adaptive_scaffold.dart';
import '../ui/core/widgets/app_update_dialog.dart';
import '../ui/features/auth/view_models/auth_view_model.dart';
import '../ui/features/auth/views/login_view.dart';
import '../ui/features/home/view_models/home_view_model.dart';
import '../ui/features/home/views/home_view.dart';
import '../ui/features/home/views/media_category_view.dart';
import '../ui/features/home/views/search_view.dart';
import '../ui/features/media_detail/views/media_detail_view.dart';
import '../ui/features/player/view_models/player_progress_tracker.dart';
import '../ui/features/player/views/player_view.dart';
import '../ui/features/profiles/view_models/profiles_view_model.dart';
import '../ui/features/profiles/views/profile_picker_view.dart';
import '../ui/features/requests/view_models/requests_view_model.dart';
import '../ui/features/requests/views/requests_view.dart';
import '../ui/features/settings/views/settings_view.dart';

/// Named route paths for Cinematex.
final class AppRoutes {
  const AppRoutes._();

  static const String splash = '/splash';
  static const String login = '/login';
  static const String profiles = '/profiles';
  static const String home = '/home';
  static const String search = '/search';
  static const String movies = '/movies';
  static const String series = '/series';
  static const String mediaDetail = '/media/:id';
  static const String player = '/player';
  static const String requests = '/requests';
  static const String settings = '/settings';

  static String mediaDetailPath(String mediaId) => '/media/$mediaId';
}

final _routerRefreshProvider = Provider<ChangeNotifier>((ref) {
  final notifier = _RouterRefreshNotifier();
  ref.listen(authViewModelProvider, (_, _) => notifier.refresh());
  ref.listen(activeProfileViewModelProvider, (_, _) => notifier.refresh());
  ref.onDispose(notifier.dispose);
  return notifier;
});

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

/// Application [GoRouter] with automatic Auth and Active Profile guards.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(_routerRefreshProvider);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final location = state.matchedLocation;
      final authState = ref.read(authViewModelProvider);

      if (authState.isLoading) {
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }

      final isAuthenticated =
          authState.asData?.value == AuthStatus.authenticated;
      if (!isAuthenticated) {
        return location == AppRoutes.login ? null : AppRoutes.login;
      }

      final profileState = ref.read(activeProfileViewModelProvider);
      if (profileState.isLoading) {
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }

      final hasProfile = profileState.asData?.value != null;
      if (!hasProfile) {
        return location == AppRoutes.profiles ? null : AppRoutes.profiles;
      }

      if (location == AppRoutes.splash ||
          location == AppRoutes.login ||
          location == AppRoutes.profiles) {
        return AppRoutes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const _SplashView(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const _RootBackGuard(child: LoginView()),
      ),
      GoRoute(
        path: AppRoutes.profiles,
        builder: (context, state) =>
            const _RootBackGuard(child: ProfilePickerView()),
      ),
      GoRoute(
        path: AppRoutes.mediaDetail,
        builder: (context, state) {
          final mediaId = state.pathParameters['id'] ?? '';
          return MediaDetailView(mediaId: mediaId);
        },
      ),
      GoRoute(
        path: AppRoutes.player,
        builder: (context, state) {
          final request = state.extra! as PlaybackRequest;
          return PlayerView(request: request);
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.search,
                builder: (context, state) => const SearchView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.movies,
                builder: (context, state) =>
                    const MediaCategoryView(type: MediaType.movie),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.series,
                builder: (context, state) =>
                    const MediaCategoryView(type: MediaType.series),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.requests,
                builder: (context, state) => const RequestsView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsView(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

class _SplashView extends ConsumerWidget {
  const _SplashView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final version = ref.watch(appVersionProvider).asData?.value ?? '';
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.movie_filter_rounded,
                    size: 64,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.appTitle,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const CircularProgressIndicator(),
                ],
              ),
            ),
            if (version.isNotEmpty)
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Text(
                    version,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AppShell extends ConsumerStatefulWidget {
  const _AppShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<_AppShell> {
  String? _promptedVersion;

  void _maybeShowUpdateDialog(AppUpdateCheckResult? result) {
    if (!mounted || result == null || !result.shouldPrompt) return;
    final key = '${result.severity.name}:${result.latestVersion}';
    if (_promptedVersion == key) return;
    _promptedVersion = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isRequired = result.severity == AppUpdateSeverity.required;
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: !isRequired,
          builder: (dialogContext) => AppUpdateDialog(
            result: result,
            onDismissOptional: () {
              unawaited(
                ref
                    .read(appUpdateViewModelProvider.notifier)
                    .dismissOptionalUpdate(),
              );
            },
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    ref.listen<AsyncValue<AppUpdateCheckResult?>>(appUpdateViewModelProvider, (
      _,
      next,
    ) {
      _maybeShowUpdateDialog(next.asData?.value);
    });
    final initialUpdate = ref.watch(appUpdateViewModelProvider).asData?.value;
    _maybeShowUpdateDialog(initialUpdate);

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final activeProfile = ref
        .watch(activeProfileViewModelProvider)
        .asData
        ?.value;
    final initial =
        activeProfile != null && activeProfile.name.trim().isNotEmpty
        ? activeProfile.name.trim().substring(0, 1).toUpperCase()
        : null;

    return _RootBackGuard(
      onBeforeExitPrompt: () {
        if (navigationShell.currentIndex != 0) {
          navigationShell.goBranch(0);
          return true;
        }
        return false;
      },
      child: AdaptiveScaffold(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          final isAlreadyHome = index == 0 && navigationShell.currentIndex == 0;
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
          if (isAlreadyHome) {
            ref.read(homeScrollToTopSignalProvider.notifier).trigger();
          }
        },
        leading: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Icon(
            Icons.movie_filter_rounded,
            color: theme.colorScheme.primary,
            size: 32,
          ),
        ),
        footerLeadingActions: [
          AdaptiveRailFooterAction(
            label: l10n.refresh,
            icon: Icons.refresh_rounded,
            onTap: () {
              ref.invalidate(homeFeedProvider);
              ref.invalidate(profileRequestsProvider);
            },
          ),
        ],
        footerTrailingActions: [
          AdaptiveRailFooterAction(
            label: activeProfile?.name.trim().isNotEmpty == true
                ? activeProfile!.name.trim()
                : l10n.switchProfile,
            tooltip: l10n.switchProfile,
            customIcon: CircleAvatar(
              radius: 14,
              backgroundColor: theme.colorScheme.primaryContainer,
              foregroundColor: theme.colorScheme.onPrimaryContainer,
              child: initial != null
                  ? Text(
                      initial,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    )
                  : const Icon(Icons.person_rounded, size: 16),
            ),
            onTap: () {
              unawaited(
                ref
                    .read(activeProfileViewModelProvider.notifier)
                    .clearProfile(),
              );
            },
          ),
        ],
        destinations: [
          AdaptiveDestination(
            label: l10n.navHome,
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
          ),
          AdaptiveDestination(
            label: l10n.navSearch,
            icon: Icons.search_outlined,
            selectedIcon: Icons.search_rounded,
          ),
          AdaptiveDestination(
            label: l10n.navMovies,
            icon: Icons.movie_outlined,
            selectedIcon: Icons.movie_rounded,
          ),
          AdaptiveDestination(
            label: l10n.navSeries,
            icon: Icons.tv_outlined,
            selectedIcon: Icons.tv_rounded,
          ),
          AdaptiveDestination(
            label: l10n.navRequests,
            icon: Icons.add_to_queue_outlined,
            selectedIcon: Icons.add_to_queue_rounded,
          ),
          AdaptiveDestination(
            label: l10n.navSettings,
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings_rounded,
            isFooter: true,
          ),
        ],
        body: navigationShell,
      ),
    );
  }
}

/// Intercepts system Back on root routes to avoid accidental app exit on TV.
class _RootBackGuard extends StatelessWidget {
  const _RootBackGuard({required this.child, this.onBeforeExitPrompt});

  final Widget child;
  final bool Function()? onBeforeExitPrompt;

  Future<void> _confirmExit(BuildContext context) async {
    if (onBeforeExitPrompt?.call() ?? false) return;
    final l10n = AppLocalizations.of(context);
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.exitAppTitle),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.exitAppConfirm),
          ),
        ],
      ),
    );
    if (shouldExit == true) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _confirmExit(context);
      },
      child: child,
    );
  }
}
