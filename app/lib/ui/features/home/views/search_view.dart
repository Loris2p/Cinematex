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

/// Dedicated catalog search screen reachable from the navigation rail.
class SearchView extends ConsumerStatefulWidget {
  const SearchView({super.key});

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(homeSearchQueryProvider);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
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
    final searchQuery = ref.watch(homeSearchQueryProvider);

    final title = tokens.sectionHeaderUppercase
        ? l10n.navSearch.toUpperCase()
        : l10n.navSearch;

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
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
                const SizedBox(width: 24),
                Expanded(
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: TvTextField(
                        controller: _searchController,
                        onChanged: (value) {
                          ref
                              .read(homeSearchQueryProvider.notifier)
                              .setQuery(value);
                        },
                        decoration: InputDecoration(
                          hintText: l10n.searchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: searchQuery.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchController.clear();
                                    ref
                                        .read(homeSearchQueryProvider.notifier)
                                        .clear();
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
              ],
            ),
          ),
          Expanded(
            child: FocusTraversalOrder(
              order: const NumericFocusOrder(2),
              child: feedAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => ErrorView(
                  message: l10n.genericError(error.toString()),
                  onRetry: () => ref.invalidate(homeFeedProvider),
                ),
                data: (feed) {
                  if (feed.isEmpty) {
                    return _SearchPlaceholder(
                      icon: Icons.movie_creation_outlined,
                      title: l10n.emptyCatalogTitle,
                      subtitle: l10n.emptyCatalogSubtitle,
                    );
                  }

                  if (searchQuery.trim().isEmpty) {
                    return _SearchPlaceholder(
                      icon: Icons.search_rounded,
                      title: l10n.navSearch,
                      subtitle: l10n.searchHint,
                    );
                  }

                  final results = feed.search(searchQuery);
                  if (results.isEmpty) {
                    return _SearchPlaceholder(
                      icon: Icons.search_off_rounded,
                      title: l10n.emptySearchTitle,
                      subtitle: l10n.emptySearchSubtitle,
                    );
                  }

                  final landscape = tokens.useLandscapeCards();
                  return CustomScrollView(
                    controller: _scrollController,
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
                          gridDelegate:
                              SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: landscape ? 300 : 190,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                                childAspectRatio: landscape ? 1.38 : 0.57,
                              ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final media = results[index];
                            final progress = media.id != null
                                ? feed.progressByMediaId[media.id!]
                                : null;
                            return MediaPosterCard(
                              media: media,
                              progress: progress,
                              width: double.infinity,
                              landscape: landscape,
                              onTap: () => _openMedia(media),
                            );
                          }, childCount: results.length),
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

class _SearchPlaceholder extends StatelessWidget {
  const _SearchPlaceholder({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          ],
        ),
      ),
    );
  }
}
