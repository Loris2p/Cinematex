import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/generated/app_localizations.dart';
import '../../../../routing/app_router.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/focusable_card.dart';
import '../../player/view_models/player_progress_tracker.dart';
import '../view_models/media_detail_view_model.dart';

/// Detail screen for a movie or series with backdrop, poster, synopsis,
/// resume/play CTA and season/episode browser with playback progress.
class MediaDetailView extends ConsumerStatefulWidget {
  const MediaDetailView({super.key, required this.mediaId});

  final String mediaId;

  @override
  ConsumerState<MediaDetailView> createState() => _MediaDetailViewState();
}

class _MediaDetailViewState extends ConsumerState<MediaDetailView> {
  int? _selectedSeason;
  bool _initialFocusRequested = false;
  final ScrollController _scrollController = ScrollController();
  final FocusNode _primaryActionFocusNode = FocusNode(
    debugLabel: 'MediaDetailPrimaryAction',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    _primaryActionFocusNode.dispose();
    super.dispose();
  }

  void _scrollHeaderIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (FocusManager.instance.highlightMode !=
          FocusHighlightMode.traditional) {
        return;
      }
      if (_scrollController.offset <= 0) return;
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  void _openPlayer(PlaybackRequest request) {
    unawaited(context.push(AppRoutes.player, extra: request));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final detailAsync = ref.watch(mediaDetailProvider(widget.mediaId));

    return Scaffold(
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(
          message: l10n.genericError(error.toString()),
          onRetry: () => ref.invalidate(mediaDetailProvider(widget.mediaId)),
        ),
        data: (detail) {
          if (detail == null) {
            return ErrorView(
              icon: Icons.movie_outlined,
              message: l10n.mediaNotFound,
              onRetry: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
            );
          }

          final seasons = detail.seasons;
          final effectiveSeason =
              (_selectedSeason != null && seasons.contains(_selectedSeason))
              ? _selectedSeason
              : (detail.primaryEpisode?.season ??
                    (seasons.isNotEmpty ? seasons.first : null));

          if (!_initialFocusRequested) {
            _initialFocusRequested = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _primaryActionFocusNode.canRequestFocus) {
                _primaryActionFocusNode.requestFocus();
              }
            });
          }

          return _MediaDetailBody(
            detail: detail,
            selectedSeason: effectiveSeason,
            scrollController: _scrollController,
            onHeaderFocus: _scrollHeaderIntoView,
            primaryActionFocusNode: _primaryActionFocusNode,
            onSelectSeason: (season) {
              setState(() => _selectedSeason = season);
            },
            onPlayMovie: (fromStart) {
              final startSec = fromStart
                  ? 0
                  : (detail.movieProgress?.completed == false
                        ? (detail.movieProgress?.positionSec ?? 0)
                        : 0);
              _openPlayer(
                PlaybackRequest(
                  media: detail.media,
                  startPositionSec: startSec,
                ),
              );
            },
            onPlayEpisode: (episode, fromStart) {
              final epProgress = episode.id != null
                  ? detail.progressByEpisodeId[episode.id!]
                  : null;
              final startSec = fromStart
                  ? 0
                  : (epProgress?.completed == false
                        ? (epProgress?.positionSec ?? 0)
                        : 0);
              _openPlayer(
                PlaybackRequest(
                  media: detail.media,
                  episode: episode,
                  episodes: detail.episodes,
                  startPositionSec: startSec,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _MediaDetailBody extends StatelessWidget {
  const _MediaDetailBody({
    required this.detail,
    required this.selectedSeason,
    required this.scrollController,
    required this.onHeaderFocus,
    required this.primaryActionFocusNode,
    required this.onSelectSeason,
    required this.onPlayMovie,
    required this.onPlayEpisode,
  });

  final MediaDetailState detail;
  final int? selectedSeason;
  final ScrollController scrollController;
  final VoidCallback onHeaderFocus;
  final FocusNode primaryActionFocusNode;
  final ValueChanged<int> onSelectSeason;
  final ValueChanged<bool> onPlayMovie;
  final void Function(Episode episode, bool fromStart) onPlayEpisode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final media = detail.media;
    final hasBackdrop =
        media.backdropUrl.startsWith('http://') ||
        media.backdropUrl.startsWith('https://');
    final hasPoster =
        media.posterUrl.startsWith('http://') ||
        media.posterUrl.startsWith('https://');

    final isSeries = media.type == MediaType.series;
    final primaryEpisode = detail.primaryEpisode;
    final primaryProgress = isSeries
        ? detail.primaryEpisodeProgress
        : detail.movieProgress;
    final canResume =
        primaryProgress != null &&
        !primaryProgress.completed &&
        primaryProgress.positionSec > 0;

    return CustomScrollView(
      controller: scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 160,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasBackdrop)
                  CachedNetworkImage(
                    imageUrl: media.backdropUrl,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => Container(
                      color: theme.colorScheme.surfaceContainerHigh,
                    ),
                    errorWidget: (_, _, _) => Container(
                      color: theme.colorScheme.surfaceContainerHigh,
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          theme.colorScheme.primary.withValues(alpha: 0.28),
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
                        tokens.heroScrimBottom.withValues(alpha: 0.45),
                        Colors.transparent,
                        tokens.heroScrimBottom,
                      ],
                      stops: const [0.0, 0.35, 1.0],
                    ),
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Focus(
                        canRequestFocus: false,
                        onFocusChange: (hasFocus) {
                          if (hasFocus) onHeaderFocus();
                        },
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            if (context.canPop()) context.pop();
                          },
                          icon: const Icon(Icons.arrow_back_rounded),
                          label: Text(l10n.backButton),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          sliver: SliverToBoxAdapter(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 600;
                final posterWidget = ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                  child: SizedBox(
                    width: compact ? 120 : 170,
                    height: compact ? 180 : 255,
                    child: hasPoster
                        ? CachedNetworkImage(
                            imageUrl: media.posterUrl,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) =>
                                _PosterPlaceholder(media: media),
                          )
                        : _PosterPlaceholder(media: media),
                  ),
                );

                final infoColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Chip(
                      label: Text(
                        isSeries ? l10n.mediaTypeSeries : l10n.mediaTypeMovie,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      media.title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (media.overview.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        media.overview,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.85,
                          ),
                          height: 1.45,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Focus(
                      canRequestFocus: false,
                      onFocusChange: (hasFocus) {
                        if (hasFocus) onHeaderFocus();
                      },
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            focusNode: primaryActionFocusNode,
                            autofocus: true,
                            onPressed: () {
                              if (isSeries) {
                                if (primaryEpisode != null) {
                                  onPlayEpisode(primaryEpisode, false);
                                }
                              } else {
                                onPlayMovie(false);
                              }
                            },
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(
                              _primaryActionLabel(
                                l10n: l10n,
                                isSeries: isSeries,
                                primaryEpisode: primaryEpisode,
                                progress: primaryProgress,
                                canResume: canResume,
                              ),
                            ),
                          ),
                          if (canResume)
                            OutlinedButton.icon(
                              onPressed: () {
                                if (isSeries) {
                                  if (primaryEpisode != null) {
                                    onPlayEpisode(primaryEpisode, true);
                                  }
                                } else {
                                  onPlayMovie(true);
                                }
                              },
                              icon: const Icon(Icons.replay_rounded),
                              label: Text(l10n.playFromStartButton),
                            ),
                        ],
                      ),
                    ),
                    if (!isSeries &&
                        primaryProgress != null &&
                        primaryProgress.ratio > 0) ...[
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: primaryProgress.completed
                                ? 1.0
                                : primaryProgress.ratio,
                            minHeight: 5,
                            backgroundColor: tokens.progressTrackColor,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              tokens.progressFillColor,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                );

                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      posterWidget,
                      const SizedBox(height: 16),
                      infoColumn,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    posterWidget,
                    const SizedBox(width: 24),
                    Expanded(child: infoColumn),
                  ],
                );
              },
            ),
          ),
        ),
        if (isSeries) ...[
          if (detail.seasons.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.all(24),
              sliver: SliverToBoxAdapter(
                child: Text(
                  l10n.noEpisodesTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              sliver: SliverToBoxAdapter(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final season in detail.seasons)
                      ChoiceChip(
                        label: Text(
                          season == 0
                              ? l10n.specialsSeasonLabel
                              : l10n.seasonLabel(season),
                        ),
                        selected: season == selectedSeason,
                        onSelected: (_) => onSelectSeason(season),
                      ),
                  ],
                ),
              ),
            ),
            if (selectedSeason != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 36),
                sliver: SliverList.separated(
                  itemCount: detail.episodesForSeason(selectedSeason!).length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final episode = detail.episodesForSeason(
                      selectedSeason!,
                    )[index];
                    final epProgress = episode.id != null
                        ? detail.progressByEpisodeId[episode.id!]
                        : null;
                    return _EpisodeRow(
                      episode: episode,
                      progress: epProgress,
                      onTap: () => onPlayEpisode(episode, false),
                    );
                  },
                ),
              ),
          ],
        ],
      ],
    );
  }

  static String _primaryActionLabel({
    required AppLocalizations l10n,
    required bool isSeries,
    required Episode? primaryEpisode,
    required Progress? progress,
    required bool canResume,
  }) {
    if (canResume && progress != null) {
      final time = formatPlaybackTime(progress.positionSec);
      if (isSeries && primaryEpisode != null) {
        return '${l10n.resumeAtButton(time)} · ${formatEpisodeCode(primaryEpisode)}';
      }
      return l10n.resumeAtButton(time);
    }
    if (isSeries && primaryEpisode != null) {
      return '${l10n.playButton} · ${formatEpisodeCode(primaryEpisode)}';
    }
    return l10n.playButton;
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.progress,
    required this.onTap,
  });

  final Episode episode;
  final Progress? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final watched = progress?.completed ?? false;
    final ratio = (progress != null && !watched) ? progress!.ratio : 0.0;

    return FocusableCard(
      onPressed: onTap,
      scaleOnFocus: 1.01,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  formatEpisodeCode(episode),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  episode.title.isNotEmpty
                      ? episode.title
                      : formatEpisodeCode(episode),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (watched) ...[
                const SizedBox(width: 8),
                Chip(
                  avatar: Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  label: Text(l10n.watchedBadge),
                  visualDensity: VisualDensity.compact,
                ),
              ] else if (progress != null && progress!.positionSec > 0) ...[
                const SizedBox(width: 8),
                Text(
                  formatPlaybackTime(progress!.positionSec),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              const Icon(Icons.play_circle_outline_rounded),
            ],
          ),
          if (ratio > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 4,
                backgroundColor: tokens.progressTrackColor,
                valueColor: AlwaysStoppedAnimation<Color>(
                  tokens.progressFillColor,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder({required this.media});

  final Media media;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          media.type == MediaType.movie
              ? Icons.movie_outlined
              : Icons.tv_rounded,
          size: 44,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
