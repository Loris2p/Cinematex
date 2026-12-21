import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/use_cases/home_feed_use_case.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../routing/app_router.dart';
import '../../../core/theme/app_theme_preset.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/media_poster_card.dart';
import '../../player/view_models/player_progress_tracker.dart';
import '../view_models/home_view_model.dart';

/// Main catalog screen with Hero Banner, Continue Watching, Movies, and Series.
class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    unawaited(
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _openMedia(Media media) {
    final id = media.id;
    if (id == null || id.isEmpty) return;
    unawaited(context.push(AppRoutes.mediaDetailPath(id)));
  }

  void _playMedia(Media media, Progress? progress) {
    if (media.type == MediaType.movie &&
        media.filePath != null &&
        media.filePath!.isNotEmpty) {
      final startSec = (progress != null && !progress.completed)
          ? progress.positionSec
          : 0;
      unawaited(
        context.push(
          AppRoutes.player,
          extra: PlaybackRequest(media: media, startPositionSec: startSec),
        ),
      );
      return;
    }
    _openMedia(media);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeScrollToTopSignalProvider, (_, _) => _scrollToTop());
    final l10n = AppLocalizations.of(context);
    final feedAsync = ref.watch(homeFeedProvider);

    return feedAsync.when(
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

        return _CatalogScrollView(
          controller: _scrollController,
          feed: feed,
          onTapMedia: _openMedia,
          onPlayMedia: _playMedia,
        );
      },
    );
  }
}

class _CatalogScrollView extends StatefulWidget {
  const _CatalogScrollView({
    required this.controller,
    required this.feed,
    required this.onTapMedia,
    required this.onPlayMedia,
  });

  final ScrollController controller;
  final HomeFeed feed;
  final ValueChanged<Media> onTapMedia;
  final void Function(Media media, Progress? progress) onPlayMedia;

  @override
  State<_CatalogScrollView> createState() => _CatalogScrollViewState();
}

class _CatalogScrollViewState extends State<_CatalogScrollView> {
  static const Duration _autoAdvanceInterval = Duration(seconds: 6);
  static const Duration _focusDebounceDuration = Duration(milliseconds: 180);

  int _carouselIndex = 0;
  int _slideDirection = 1;
  bool _heroHasFocus = false;
  Media? _focusedMedia;
  Timer? _autoAdvanceTimer;
  Timer? _focusDebounce;

  @override
  void initState() {
    super.initState();
    _restartAutoAdvance();
  }

  @override
  void didUpdateWidget(covariant _CatalogScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final count = widget.feed.featuredItems.length;
    if (count == 0) {
      _carouselIndex = 0;
    } else if (_carouselIndex >= count) {
      _carouselIndex = 0;
    }
    if (oldWidget.feed.featuredItems.length != count) {
      _restartAutoAdvance();
    }
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _focusDebounce?.cancel();
    super.dispose();
  }

  void _restartAutoAdvance() {
    _autoAdvanceTimer?.cancel();
    if (widget.feed.featuredItems.length <= 1) return;
    _autoAdvanceTimer = Timer.periodic(_autoAdvanceInterval, (_) {
      if (!mounted || _focusedMedia != null) return;
      final count = widget.feed.featuredItems.length;
      if (count <= 1) return;
      setState(() {
        _slideDirection = 1;
        _carouselIndex = (_carouselIndex + 1) % count;
      });
    });
  }

  void _stepCarousel(int delta) {
    final count = widget.feed.featuredItems.length;
    if (count <= 1) return;
    setState(() {
      _focusedMedia = null;
      _slideDirection = delta >= 0 ? 1 : -1;
      _carouselIndex = (_carouselIndex + delta + count) % count;
    });
    _restartAutoAdvance();
  }

  void _selectCarouselIndex(int index) {
    final count = widget.feed.featuredItems.length;
    if (index < 0 || index >= count) return;
    setState(() {
      _focusedMedia = null;
      _slideDirection = index >= _carouselIndex ? 1 : -1;
      _carouselIndex = index;
    });
    _restartAutoAdvance();
  }

  void _handleHeroFocusChange(bool hasFocus) {
    _heroHasFocus = hasFocus;
    if (hasFocus && _focusedMedia != null) {
      _focusDebounce?.cancel();
      setState(() => _focusedMedia = null);
      _restartAutoAdvance();
    }
    if (hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_heroHasFocus || !widget.controller.hasClients) return;
        if (FocusManager.instance.highlightMode !=
            FocusHighlightMode.traditional) {
          return;
        }
        if (widget.controller.offset <= 0) return;
        unawaited(
          widget.controller.animateTo(
            0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      });
    }
  }

  void _handleCardFocusChange(Media media, bool hasFocus) {
    if (!hasFocus) return;
    _focusDebounce?.cancel();
    _focusDebounce = Timer(_focusDebounceDuration, () {
      if (!mounted) return;
      if (_focusedMedia != media) {
        setState(() => _focusedMedia = media);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final feed = widget.feed;
    final featuredItems = feed.featuredItems;
    final carouselMedia = featuredItems.isNotEmpty
        ? featuredItems[_carouselIndex.clamp(0, featuredItems.length - 1)]
        : null;
    final heroMedia = _focusedMedia ?? carouselMedia;
    final heroProgress = heroMedia?.id != null
        ? feed.progressByMediaId[heroMedia!.id!]
        : null;
    final showCarouselControls =
        _focusedMedia == null && featuredItems.length > 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;

        return _BottomScrollFadeMask(
          controller: widget.controller,
          isCompact: isCompact,
          child: ListView(
            controller: widget.controller,
            padding: EdgeInsets.only(
              top: tokens.heroFullBleed ? 0 : 16,
              bottom: 32,
            ),
            children: [
              if (heroMedia != null)
                _HeroBanner(
                  media: heroMedia,
                  progress: heroProgress,
                  viewportHeight: viewportHeight,
                  onPlay: () => widget.onPlayMedia(heroMedia, heroProgress),
                  onDetails: () => widget.onTapMedia(heroMedia),
                  onHeroFocusChange: _handleHeroFocusChange,
                  carouselCount: showCarouselControls
                      ? featuredItems.length
                      : 0,
                  carouselIndex: _carouselIndex,
                  slideDirection: _slideDirection,
                  onPreviousFeatured: showCarouselControls
                      ? () => _stepCarousel(-1)
                      : null,
                  onNextFeatured: showCarouselControls
                      ? () => _stepCarousel(1)
                      : null,
                  onSelectFeatured: showCarouselControls
                      ? _selectCarouselIndex
                      : null,
                ),
              if (feed.continueWatching.isNotEmpty) ...[
                SizedBox(height: tokens.sectionSpacing),
                _MediaCarouselSection(
                  title: l10n.sectionContinueWatching,
                  items: feed.continueWatching.map((e) => e.media).toList(),
                  progressByMediaId: feed.progressByMediaId,
                  onTapMedia: widget.onTapMedia,
                  onFocusMedia: _handleCardFocusChange,
                  isContinueWatching: true,
                ),
              ],
              if (feed.movies.isNotEmpty) ...[
                SizedBox(height: tokens.sectionSpacing),
                _MediaCarouselSection(
                  title: l10n.sectionMovies,
                  items: feed.movies,
                  progressByMediaId: feed.progressByMediaId,
                  onTapMedia: widget.onTapMedia,
                  onFocusMedia: _handleCardFocusChange,
                ),
              ],
              if (feed.series.isNotEmpty) ...[
                SizedBox(height: tokens.sectionSpacing),
                _MediaCarouselSection(
                  title: l10n.sectionSeries,
                  items: feed.series,
                  progressByMediaId: feed.progressByMediaId,
                  onTapMedia: widget.onTapMedia,
                  onFocusMedia: _handleCardFocusChange,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _BottomScrollFadeMask extends StatefulWidget {
  const _BottomScrollFadeMask({
    required this.controller,
    required this.isCompact,
    required this.child,
  });

  final ScrollController controller;
  final bool isCompact;
  final Widget child;

  @override
  State<_BottomScrollFadeMask> createState() => _BottomScrollFadeMaskState();
}

class _BottomScrollFadeMaskState extends State<_BottomScrollFadeMask> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      child: widget.child,
      builder: (context, child) {
        if (!widget.controller.hasClients ||
            !widget.controller.position.hasContentDimensions) {
          return child!;
        }
        final position = widget.controller.position;
        final remaining = position.maxScrollExtent - position.pixels;
        final factor = (remaining / 100.0).clamp(0.0, 1.0);
        if (factor <= 0.01) {
          return child!;
        }

        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fadeHeight = widget.isCompact ? 36.0 : 44.0;
            final fadeStop = bounds.height > 0
                ? (1.0 - (fadeHeight / bounds.height)).clamp(0.0, 1.0)
                : 1.0;
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white,
                Colors.white,
                Colors.white.withValues(alpha: 1.0 - factor),
              ],
              stops: [0.0, fadeStop, 1.0],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

class _HeroBanner extends ConsumerWidget {
  const _HeroBanner({
    required this.media,
    required this.progress,
    this.viewportHeight,
    required this.onPlay,
    required this.onDetails,
    required this.onHeroFocusChange,
    this.carouselCount = 0,
    this.carouselIndex = 0,
    this.slideDirection = 1,
    this.onPreviousFeatured,
    this.onNextFeatured,
    this.onSelectFeatured,
  });

  final Media media;
  final Progress? progress;
  final double? viewportHeight;
  final VoidCallback onPlay;
  final VoidCallback onDetails;
  final ValueChanged<bool> onHeroFocusChange;
  final int carouselCount;
  final int carouselIndex;
  final int slideDirection;
  final VoidCallback? onPreviousFeatured;
  final VoidCallback? onNextFeatured;
  final ValueChanged<int>? onSelectFeatured;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final locale = Localizations.localeOf(context);
    final tmdbLanguage = locale.languageCode == 'fr' ? 'fr-FR' : 'en-US';
    final tmdbId = media.tmdbId;
    final details = tmdbId != null
        ? ref
              .watch(
                tmdbMediaDetailsProvider((
                  tmdbId: tmdbId,
                  type: media.type,
                  language: tmdbLanguage,
                )),
              )
              .asData
              ?.value
        : null;

    final hasBackdrop =
        media.backdropUrl.startsWith('http://') ||
        media.backdropUrl.startsWith('https://');
    final hasPoster =
        media.posterUrl.startsWith('http://') ||
        media.posterUrl.startsWith('https://');
    final canResume =
        progress != null && !progress!.completed && progress!.positionSec > 0;
    final isCompleted = progress?.completed ?? false;
    final mediaKey = ValueKey(
      media.id ?? '${media.type.wireValue}_${media.title}',
    );

    final titleWidget = Text(
      media.title,
      style: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.bold,
      ),
      textAlign: tokens.heroCentered ? TextAlign.center : TextAlign.start,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final logoUrl = details?.logoUrl;
    final titleOrLogo = (logoUrl != null && logoUrl.isNotEmpty)
        ? SizedBox(
            height: 44,
            child: CachedNetworkImage(
              imageUrl: logoUrl,
              fit: BoxFit.contain,
              alignment: tokens.heroCentered
                  ? Alignment.center
                  : Alignment.centerLeft,
              placeholder: (_, _) => titleWidget,
              errorWidget: (_, _, _) => titleWidget,
            ),
          )
        : titleWidget;

    final metadataItems = _buildMetadataLabels(details: details, l10n: l10n);
    final remainingLabel = canResume
        ? _formatRemainingTime(progress!, l10n)
        : null;

    final heroContent = Column(
      key: mediaKey,
      crossAxisAlignment: tokens.heroCentered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: tokens.heroCentered
              ? WrapAlignment.center
              : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            _HeroPill(
              label: media.type == MediaType.movie
                  ? l10n.mediaTypeMovie
                  : l10n.mediaTypeSeries,
              backgroundColor: tokens.glassSurface,
            ),
            if (canResume)
              _HeroPill(
                label: l10n.inProgressBadge,
                backgroundColor: theme.colorScheme.primary.withValues(
                  alpha: 0.22,
                ),
                foregroundColor: theme.colorScheme.primary,
              )
            else if (isCompleted)
              _HeroPill(
                label: l10n.watchedBadge,
                backgroundColor: tokens.glassSurface,
              ),
            if (metadataItems.isNotEmpty)
              Text(
                metadataItems.join(' · '),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        const SizedBox(height: 8),
        titleOrLogo,
        if (media.overview.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            media.overview,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
            ),
            textAlign: tokens.heroCentered ? TextAlign.center : TextAlign.start,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (canResume && progress!.durationSec > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  width: 140,
                  height: 4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: tokens.progressTrackColor),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress!.ratio.clamp(0.0, 1.0),
                        child: ColoredBox(color: tokens.progressFillColor),
                      ),
                    ],
                  ),
                ),
              ),
              if (remainingLabel != null)
                Text(
                  remainingLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          alignment: tokens.heroCentered
              ? WrapAlignment.center
              : WrapAlignment.start,
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              autofocus: true,
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(canResume ? l10n.resumeButton : l10n.playButton),
            ),
            OutlinedButton.icon(
              onPressed: onDetails,
              icon: const Icon(Icons.info_outline_rounded),
              label: Text(l10n.detailsButton),
            ),
          ],
        ),
      ],
    );

    final effectiveHeight = viewportHeight ?? MediaQuery.sizeOf(context).height;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final minHeroHeight = isCompact
            ? (effectiveHeight * 0.58).clamp(300.0, 480.0)
            : (effectiveHeight * 0.65).clamp(320.0, 620.0);

        final carouselControls = carouselCount > 1
            ? _HeroCarouselControls(
                count: carouselCount,
                activeIndex: carouselIndex,
                onPrevious: onPreviousFeatured,
                onNext: onNextFeatured,
                onSelect: onSelectFeatured,
              )
            : null;

        final foreground = tokens.heroCentered
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: heroContent,
                      ),
                    ),
                  ),
                  if (carouselControls != null) ...[
                    const SizedBox(height: 12),
                    carouselControls,
                  ],
                ],
              )
            : isCompact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.bottomLeft,
                      children: [...previousChildren, ?currentChild],
                    ),
                    child: heroContent,
                  ),
                  if (carouselControls != null) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: carouselControls,
                    ),
                  ],
                ],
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
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                              alignment: Alignment.bottomLeft,
                              children: [...previousChildren, ?currentChild],
                            ),
                        child: heroContent,
                      ),
                    ),
                  ),
                  if (carouselControls != null) ...[
                    const SizedBox(width: 16),
                    carouselControls,
                  ],
                ],
              );

        final banner = Focus(
          canRequestFocus: false,
          onFocusChange: onHeroFocusChange,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              tokens.heroFullBleed ? 0 : tokens.cardRadius,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 450),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final incomingKey = ValueKey(
                        'bg_${media.id ?? media.title}',
                      );
                      final isIncoming = child.key == incomingKey;
                      final offsetTween = isIncoming
                          ? Tween<Offset>(
                              begin: Offset(0.06 * slideDirection, 0),
                              end: Offset.zero,
                            )
                          : Tween<Offset>(
                              begin: Offset(-0.04 * slideDirection, 0),
                              end: Offset.zero,
                            );
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: animation.drive(offsetTween),
                          child: child,
                        ),
                      );
                    },
                    child: SizedBox.expand(
                      key: ValueKey('bg_${media.id ?? media.title}'),
                      child: hasBackdrop
                          ? CachedNetworkImage(
                              imageUrl: media.backdropUrl,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => Container(
                                color: theme.colorScheme.surfaceContainerHigh,
                              ),
                              errorWidget: (_, _, _) => Container(
                                color: theme.colorScheme.surfaceContainerHigh,
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    theme.colorScheme.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                    theme.colorScheme.surfaceContainerHigh,
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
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
                ),
                if (!tokens.heroCentered)
                  Positioned.fill(
                    child: DecoratedBox(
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
                  ),
                Container(
                  constraints: BoxConstraints(minHeight: minHeroHeight),
                  alignment: Alignment.bottomLeft,
                  padding: EdgeInsets.fromLTRB(
                    isCompact ? 16 : 24,
                    isCompact ? 24 : 32,
                    isCompact ? 16 : 24,
                    16,
                  ),
                  child: foreground,
                ),
              ],
            ),
          ),
        );

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.heroFullBleed ? 0 : (isCompact ? 12 : 20),
          ),
          child: banner,
        );
      },
    );
  }

  static List<String> _buildMetadataLabels({
    required TmdbMediaDetails? details,
    required AppLocalizations l10n,
  }) {
    if (details == null) return const <String>[];
    final items = <String>[];
    if (details.releaseYear != null) {
      items.add('${details.releaseYear}');
    }
    if (details.voteAverage != null) {
      items.add('★ ${details.voteAverage!.toStringAsFixed(1)}');
    }
    if (details.runtimeMinutes != null) {
      items.add(_formatRuntime(details.runtimeMinutes!));
    } else if (details.numberOfSeasons != null) {
      items.add(l10n.seasonsCount(details.numberOfSeasons!));
    }
    if (details.genres.isNotEmpty) {
      items.add(details.genres.take(2).join(', '));
    }
    return items;
  }

  static String _formatRuntime(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours <= 0) return '$minutes min';
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes.toString().padLeft(2, '0')}';
  }

  static String? _formatRemainingTime(
    Progress progress,
    AppLocalizations l10n,
  ) {
    final remainingSec = progress.durationSec - progress.positionSec;
    if (remainingSec <= 0) return null;
    final totalMinutes = (remainingSec / 60).ceil();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours > 0) {
      return l10n.remainingTimeHoursMinutes(hours, minutes);
    }
    return l10n.remainingTimeMinutes(totalMinutes);
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.label,
    required this.backgroundColor,
    this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: foregroundColor,
        ),
      ),
    );
  }
}

class _HeroCarouselControls extends StatelessWidget {
  const _HeroCarouselControls({
    required this.count,
    required this.activeIndex,
    this.onPrevious,
    this.onNext,
    this.onSelect,
  });

  final int count;
  final int activeIndex;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.glassSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            tooltip: l10n.heroPreviousFeatured,
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          for (var i = 0; i < count; i++)
            GestureDetector(
              onTap: onSelect != null ? () => onSelect!(i) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == activeIndex ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == activeIndex
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            tooltip: l10n.heroNextFeatured,
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _MediaCarouselSection extends StatelessWidget {
  const _MediaCarouselSection({
    required this.title,
    required this.items,
    required this.progressByMediaId,
    required this.onTapMedia,
    this.onFocusMedia,
    this.isContinueWatching = false,
  });

  final String title;
  final List<Media> items;
  final Map<String, Progress> progressByMediaId;
  final ValueChanged<Media> onTapMedia;
  final void Function(Media media, bool hasFocus)? onFocusMedia;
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
              Flexible(
                child: Text(
                  headerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                onFocusChange: onFocusMedia != null
                    ? (hasFocus) => onFocusMedia!(media, hasFocus)
                    : null,
              );
            },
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
