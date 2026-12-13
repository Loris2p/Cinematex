import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/use_cases/home_feed_use_case.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../routing/app_router.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/theme/theme_view_model.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/media_poster_card.dart';
import '../view_models/home_view_model.dart';

/// Main catalog screen with Hero Banner, Continue Watching, Movies, Series,
/// instant local search and live 5-theme preset switcher.
class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openMedia(Media media) {
    final id = media.id;
    if (id == null || id.isEmpty) return;
    unawaited(context.push(AppRoutes.mediaDetailPath(id)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final feedAsync = ref.watch(homeFeedProvider);
    final searchQuery = ref.watch(homeSearchQueryProvider);
    final activePreset =
        ref.watch(themePresetViewModelProvider).asData?.value ??
        AppThemePreset.netflix;

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        children: [
          FocusTraversalOrder(
            order: const NumericFocusOrder(2),
            child: _HomeTopBar(
              searchController: _searchController,
              searchQuery: searchQuery,
              activePreset: activePreset,
              onSearchChanged: (value) {
                ref.read(homeSearchQueryProvider.notifier).setQuery(value);
              },
              onClearSearch: () {
                _searchController.clear();
                ref.read(homeSearchQueryProvider.notifier).clear();
              },
              onSelectTheme: (preset) {
                unawaited(
                  ref
                      .read(themePresetViewModelProvider.notifier)
                      .setPreset(preset),
                );
              },
              onRefresh: () => ref.invalidate(homeFeedProvider),
            ),
          ),
          Expanded(
            child: FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: feedAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => ErrorView(
                  message: l10n.genericError(error.toString()),
                  onRetry: () => ref.invalidate(homeFeedProvider),
                ),
                data: (feed) {
                  if (feed.isEmpty) {
                    return _EmptyState(
                      icon: Icons.movie_creation_outlined,
                      title: l10n.emptyCatalogTitle,
                      subtitle: l10n.emptyCatalogSubtitle,
                      onRefresh: () => ref.invalidate(homeFeedProvider),
                    );
                  }

                  if (searchQuery.trim().isNotEmpty) {
                    final results = feed.search(searchQuery);
                    if (results.isEmpty) {
                      return _EmptyState(
                        icon: Icons.search_off_rounded,
                        title: l10n.emptySearchTitle,
                        subtitle: l10n.emptySearchSubtitle,
                      );
                    }
                    return _SearchResultsGrid(
                      results: results,
                      progressByMediaId: feed.progressByMediaId,
                      onTapMedia: _openMedia,
                    );
                  }

                  return _CatalogScrollView(feed: feed, onTapMedia: _openMedia);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeTopBar extends StatelessWidget {
  const _HomeTopBar({
    required this.searchController,
    required this.searchQuery,
    required this.activePreset,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSelectTheme,
    required this.onRefresh,
  });

  final TextEditingController searchController;
  final String searchQuery;
  final AppThemePreset activePreset;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<AppThemePreset> onSelectTheme;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TvTextField(
                controller: searchController,
                onChanged: onSearchChanged,
                decoration: InputDecoration(
                  hintText: l10n.searchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: onClearSearch,
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: theme.colorScheme.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          PopupMenuButton<AppThemePreset>(
            tooltip: l10n.themeSectionTitle,
            initialValue: activePreset,
            onSelected: onSelectTheme,
            itemBuilder: (context) => [
              for (final preset in AppThemePreset.values)
                CheckedPopupMenuItem<AppThemePreset>(
                  value: preset,
                  checked: preset == activePreset,
                  child: Text(_presetLabel(preset, l10n)),
                ),
            ],
            child: Chip(
              avatar: Icon(
                Icons.palette_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              label: Text(_presetLabel(activePreset, l10n)),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: l10n.refresh,
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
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

class _CatalogScrollView extends StatelessWidget {
  const _CatalogScrollView({required this.feed, required this.onTapMedia});

  final HomeFeed feed;
  final ValueChanged<Media> onTapMedia;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final featured = feed.featured;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (featured != null)
          _HeroBanner(
            media: featured,
            progress: featured.id != null
                ? feed.progressByMediaId[featured.id!]
                : null,
            onOpen: () => onTapMedia(featured),
          ),
        if (feed.continueWatching.isNotEmpty) ...[
          SizedBox(height: tokens.sectionSpacing),
          _MediaCarouselSection(
            title: l10n.sectionContinueWatching,
            items: feed.continueWatching.map((e) => e.media).toList(),
            progressByMediaId: feed.progressByMediaId,
            onTapMedia: onTapMedia,
            isContinueWatching: true,
          ),
        ],
        if (feed.movies.isNotEmpty) ...[
          SizedBox(height: tokens.sectionSpacing),
          _MediaCarouselSection(
            title: l10n.sectionMovies,
            items: feed.movies,
            progressByMediaId: feed.progressByMediaId,
            onTapMedia: onTapMedia,
          ),
        ],
        if (feed.series.isNotEmpty) ...[
          SizedBox(height: tokens.sectionSpacing),
          _MediaCarouselSection(
            title: l10n.sectionSeries,
            items: feed.series,
            progressByMediaId: feed.progressByMediaId,
            onTapMedia: onTapMedia,
          ),
        ],
      ],
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.media,
    required this.progress,
    required this.onOpen,
  });

  final Media media;
  final Progress? progress;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final hasBackdrop =
        media.backdropUrl.startsWith('http://') ||
        media.backdropUrl.startsWith('https://');
    final hasPoster =
        media.posterUrl.startsWith('http://') ||
        media.posterUrl.startsWith('https://');
    final canResume =
        progress != null && !progress!.completed && progress!.positionSec > 0;

    final heroContent = Column(
      crossAxisAlignment: tokens.heroCentered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: tokens.glassSurface,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            media.type == MediaType.movie
                ? l10n.mediaTypeMovie
                : l10n.mediaTypeSeries,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          media.title,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: tokens.heroCentered ? TextAlign.center : TextAlign.start,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (media.overview.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            media.overview,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
            ),
            textAlign: tokens.heroCentered ? TextAlign.center : TextAlign.start,
            maxLines: tokens.heroHeight <= 240 ? 2 : 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          alignment: tokens.heroCentered
              ? WrapAlignment.center
              : WrapAlignment.start,
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              autofocus: true,
              onPressed: onOpen,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(canResume ? l10n.resumeButton : l10n.playButton),
            ),
            OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.info_outline_rounded),
              label: Text(l10n.detailsButton),
            ),
          ],
        ),
      ],
    );

    final banner = ClipRRect(
      borderRadius: BorderRadius.circular(
        tokens.heroFullBleed ? 0 : tokens.cardRadius,
      ),
      child: SizedBox(
        height: tokens.heroHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasBackdrop)
              CachedNetworkImage(
                imageUrl: media.backdropUrl,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    Container(color: theme.colorScheme.surfaceContainerHigh),
                errorWidget: (_, _, _) =>
                    Container(color: theme.colorScheme.surfaceContainerHigh),
              )
            else
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      theme.colorScheme.primary.withValues(alpha: 0.25),
                      theme.colorScheme.surfaceContainerHigh,
                    ],
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    tokens.heroScrimBottom.withValues(alpha: 0.55),
                    tokens.heroScrimBottom,
                  ],
                  stops: const [0.0, 0.52, 1.0],
                ),
              ),
            ),
            if (!tokens.heroCentered)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      tokens.heroScrimBottom.withValues(alpha: 0.85),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.65],
                  ),
                ),
              ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 20,
              child: tokens.heroCentered
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: heroContent,
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (tokens.heroShowPosterThumb && hasPoster) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              tokens.cardRadius * 0.75,
                            ),
                            child: SizedBox(
                              width: 108,
                              height: 162,
                              child: CachedNetworkImage(
                                imageUrl: media.posterUrl,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                        ],
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: heroContent,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.heroFullBleed ? 0 : 20),
      child: banner,
    );
  }
}

class _MediaCarouselSection extends StatelessWidget {
  const _MediaCarouselSection({
    required this.title,
    required this.items,
    required this.progressByMediaId,
    required this.onTapMedia,
    this.isContinueWatching = false,
  });

  final String title;
  final List<Media> items;
  final Map<String, Progress> progressByMediaId;
  final ValueChanged<Media> onTapMedia;
  final bool isContinueWatching;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final landscape = tokens.useLandscapeCards(
      isContinueWatching: isContinueWatching,
    );
    final cardWidth = tokens.cardWidth(isContinueWatching: isContinueWatching);
    final carouselHeight = landscape
        ? (cardWidth * 9 / 16) + 52
        : (cardWidth * 3 / 2) + 52;
    final headerText = tokens.sectionHeaderUppercase
        ? title.toUpperCase()
        : title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Text(
                headerText,
                style:
                    (tokens.sectionHeaderUppercase
                            ? theme.textTheme.titleMedium
                            : theme.textTheme.titleLarge)
                        ?.copyWith(
                          fontWeight: FontWeight.bold,
                          letterSpacing: tokens.sectionHeaderUppercase
                              ? 2.0
                              : null,
                        ),
              ),
              if (tokens.showSectionCounts) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${items.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: carouselHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              final media = items[index];
              final progress = media.id != null
                  ? progressByMediaId[media.id!]
                  : null;
              return MediaPosterCard(
                media: media,
                progress: progress,
                width: cardWidth,
                landscape: landscape,
                onTap: () => onTapMedia(media),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchResultsGrid extends StatelessWidget {
  const _SearchResultsGrid({
    required this.results,
    required this.progressByMediaId,
    required this.onTapMedia,
  });

  final List<Media> results;
  final Map<String, Progress> progressByMediaId;
  final ValueChanged<Media> onTapMedia;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final landscape = tokens.useLandscapeCards();

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.sectionSearchResults(results.length),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: landscape ? 300 : 190,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: landscape ? 1.38 : 0.57,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final media = results[index];
              final progress = media.id != null
                  ? progressByMediaId[media.id!]
                  : null;
              return MediaPosterCard(
                media: media,
                progress: progress,
                width: double.infinity,
                landscape: landscape,
                onTap: () => onTapMedia(media),
              );
            }, childCount: results.length),
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onRefresh,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (onRefresh != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(l10n.refresh),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
