import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../theme/app_theme_preset.dart';
import 'focusable_card.dart';

/// Poster or 16:9 landscape card for a movie or series with unified
/// touch/mouse/D-Pad focus and optional playback progress bar.
class MediaPosterCard extends StatelessWidget {
  const MediaPosterCard({
    super.key,
    required this.media,
    required this.onTap,
    this.onFocusChange,
    this.progress,
    this.width = 160,
    this.landscape = false,
    this.showTypeBadge = true,
    this.autofocus = false,
  });

  final Media media;
  final VoidCallback onTap;
  final ValueChanged<bool>? onFocusChange;
  final Progress? progress;
  final double width;
  final bool landscape;
  final bool showTypeBadge;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = CinematexThemeTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final hasPoster =
        media.posterUrl.startsWith('http://') ||
        media.posterUrl.startsWith('https://');
    final hasBackdrop =
        media.backdropUrl.startsWith('http://') ||
        media.backdropUrl.startsWith('https://');
    final imageUrl = landscape
        ? (hasBackdrop ? media.backdropUrl : (hasPoster ? media.posterUrl : ''))
        : (hasPoster ? media.posterUrl : '');
    final ratio = progress != null && !progress!.completed
        ? progress!.ratio
        : null;

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: landscape ? 16 / 9 : 2 / 3,
            child: FocusableCard(
              autofocus: autofocus,
              onPressed: onTap,
              onFocusChange: onFocusChange,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => _PosterFallback(media: media),
                      errorWidget: (_, _, _) => _PosterFallback(media: media),
                    )
                  else
                    _PosterFallback(media: media),
                  if (landscape)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.45),
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                  if (showTypeBadge)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.glassSurface,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          media.type == MediaType.movie
                              ? l10n.mediaTypeMovie
                              : l10n.mediaTypeSeries,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (ratio != null && ratio > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 4,
                        color: tokens.progressTrackColor,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(color: tokens.progressFillColor),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            media.title,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback({required this.media});

  final Media media;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.surfaceContainerHigh,
            theme.colorScheme.surface,
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                media.type == MediaType.movie
                    ? Icons.movie_outlined
                    : Icons.tv_rounded,
                size: 36,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              Text(
                media.title,
                style: theme.textTheme.labelMedium,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
