import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../../routing/app_router.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/media_poster_card.dart';
import '../view_models/home_view_model.dart';

/// Dedicated catalog grid screen for Movies or Series, reusing [homeFeedProvider]
/// and adapting card geometry to the active [CinematexThemeTokens].
class MediaCategoryView extends ConsumerStatefulWidget {
  const MediaCategoryView({super.key, required this.type});

  final MediaType type;

  @override
  ConsumerState<MediaCategoryView> createState() => _MediaCategoryViewState();
}

class _MediaCategoryViewState extends ConsumerState<MediaCategoryView> {
  final _searchController = TextEditingController();
  String _query = '';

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
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final feedAsync = ref.watch(homeFeedProvider);

    final isMovie = widget.type == MediaType.movie;
    final rawTitle = isMovie ? l10n.sectionMovies : l10n.sectionSeries;
    final title = tokens.sectionHeaderUppercase
        ? rawTitle.toUpperCase()
        : rawTitle;

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        children: [
          FocusTraversalOrder(
            order: const NumericFocusOrder(2),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Row(
                children: [
                  Icon(
                    isMovie ? Icons.movie_rounded : Icons.tv_rounded,
                    color: theme.colorScheme.primary,
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      letterSpacing: tokens.sectionHeaderUppercase ? 2.0 : null,
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: TvTextField(
                          controller: _searchController,
                          onChanged: (value) => setState(() => _query = value),
                          decoration: InputDecoration(
                            hintText: l10n.searchHint,
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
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
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: l10n.refresh,
                    onPressed: () => ref.invalidate(homeFeedProvider),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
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
                  final allItems = isMovie ? feed.movies : feed.series;
                  final trimmed = _query.trim().toLowerCase();
                  final items = trimmed.isEmpty
                      ? allItems
                      : allItems
                            .where(
                              (m) =>
                                  m.title.toLowerCase().contains(trimmed) ||
                                  m.overview.toLowerCase().contains(trimmed),
                            )
                            .toList();

                  if (items.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              trimmed.isEmpty
                                  ? (isMovie
                                        ? Icons.movie_creation_outlined
                                        : Icons.tv_off_rounded)
                                  : Icons.search_off_rounded,
                              size: 52,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              trimmed.isEmpty
                                  ? l10n.emptyCatalogTitle
                                  : l10n.emptySearchTitle,
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              trimmed.isEmpty
                                  ? l10n.emptyCatalogSubtitle
                                  : l10n.emptySearchSubtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final continueItems = trimmed.isEmpty
                      ? feed.continueWatching
                            .map((e) => e.media)
                            .where((m) => m.type == widget.type)
                            .toList()
                      : const <Media>[];

                  final landscapeGrid = tokens.useLandscapeCards();
                  final continueLandscape = tokens.useLandscapeCards(
                    isContinueWatching: true,
                  );
                  final continueCardWidth = tokens.cardWidth(
                    isContinueWatching: true,
                  );
                  final continueHeight = continueLandscape
                      ? (continueCardWidth * 9 / 16) + 52
                      : (continueCardWidth * 3 / 2) + 52;

                  return CustomScrollView(
                    slivers: [
                      if (continueItems.isNotEmpty) ...[
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                          sliver: SliverToBoxAdapter(
                            child: Text(
                              tokens.sectionHeaderUppercase
                                  ? l10n.sectionContinueWatching.toUpperCase()
                                  : l10n.sectionContinueWatching,
                              style:
                                  (tokens.sectionHeaderUppercase
                                          ? theme.textTheme.titleMedium
                                          : theme.textTheme.titleLarge)
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        letterSpacing:
                                            tokens.sectionHeaderUppercase
                                            ? 2.0
                                            : null,
                                      ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: continueHeight,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 6,
                              ),
                              itemCount: continueItems.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 16),
                              itemBuilder: (context, index) {
                                final media = continueItems[index];
                                final progress = media.id != null
                                    ? feed.progressByMediaId[media.id!]
                                    : null;
                                return MediaPosterCard(
                                  media: media,
                                  progress: progress,
                                  width: continueCardWidth,
                                  landscape: continueLandscape,
                                  showTypeBadge: false,
                                  autofocus: index == 0,
                                  onTap: () => _openMedia(media),
                                );
                              },
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: tokens.sectionSpacing),
                        ),
                      ],
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: landscapeGrid ? 300 : 190,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                                childAspectRatio: landscapeGrid ? 1.38 : 0.57,
                              ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final media = items[index];
                            final progress = media.id != null
                                ? feed.progressByMediaId[media.id!]
                                : null;
                            return MediaPosterCard(
                              media: media,
                              progress: progress,
                              width: double.infinity,
                              landscape: landscapeGrid,
                              showTypeBadge: false,
                              autofocus: continueItems.isEmpty && index == 0,
                              onTap: () => _openMedia(media),
                            );
                          }, childCount: items.length),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
