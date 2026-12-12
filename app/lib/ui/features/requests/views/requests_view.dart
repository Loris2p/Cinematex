import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../config/env_config.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../routing/app_router.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../../core/widgets/error_view.dart';
import '../../home/view_models/home_view_model.dart';
import '../view_models/requests_view_model.dart';

/// Programme request & status tracking screen (TMDB search + manual fallback,
/// strictly without any torrent or admin reference).
class RequestsView extends ConsumerStatefulWidget {
  const RequestsView({super.key});

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView> {
  final _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _queryController.text.trim();
    if (query.isEmpty || !EnvConfig.isTmdbConfigured) return;
    final locale = Localizations.localeOf(context);
    final tmdbLang = locale.languageCode == 'fr' ? 'fr-FR' : 'en-US';
    await ref
        .read(requestsViewModelProvider.notifier)
        .searchTmdb(query, language: tmdbLang);
  }

  Future<void> _submit({
    required String title,
    int? tmdbId,
    String? posterUrl,
  }) async {
    final l10n = AppLocalizations.of(context);
    try {
      final created = await ref
          .read(requestsViewModelProvider.notifier)
          .submitRequest(title: title, tmdbId: tmdbId, posterUrl: posterUrl);
      if (created != null && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.requestSubmittedSnack(created.title)),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.genericError(e.toString())),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final formState = ref.watch(requestsViewModelProvider);
    final requestsAsync = ref.watch(profileRequestsProvider);
    final catalog =
        ref.watch(homeFeedProvider).asData?.value.allMedia ?? const <Media>[];
    final typedQuery = _queryController.text.trim();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.requestNewTitle,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.refresh,
              onPressed: () => ref.invalidate(profileRequestsProvider),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<MediaType>(
                  segments: [
                    ButtonSegment<MediaType>(
                      value: MediaType.movie,
                      icon: const Icon(Icons.movie_outlined),
                      label: Text(l10n.mediaTypeMovie),
                    ),
                    ButtonSegment<MediaType>(
                      value: MediaType.series,
                      icon: const Icon(Icons.tv_rounded),
                      label: Text(l10n.mediaTypeSeries),
                    ),
                  ],
                  selected: {formState.selectedType},
                  onSelectionChanged: (selection) {
                    ref
                        .read(requestsViewModelProvider.notifier)
                        .setMediaType(selection.first);
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TvTextField(
                        controller: _queryController,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => unawaited(_runSearch()),
                        decoration: InputDecoration(
                          hintText: l10n.requestSearchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    if (EnvConfig.isTmdbConfigured) ...[
                      const SizedBox(width: 12),
                      FilledButton.tonal(
                        onPressed: typedQuery.isEmpty
                            ? null
                            : () => unawaited(_runSearch()),
                        child: Text(l10n.requestSearchButton),
                      ),
                    ],
                  ],
                ),
                if (!EnvConfig.isTmdbConfigured) ...[
                  const SizedBox(height: 10),
                  Text(
                    l10n.requestTmdbNotConfigured,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (typedQuery.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: formState.submitting
                          ? null
                          : () => unawaited(_submit(title: typedQuery)),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(l10n.requestSubmitManualButton(typedQuery)),
                    ),
                  ),
                ],
                formState.results.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      l10n.genericError(error.toString()),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  data: (results) {
                    if (results.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        children: [
                          for (final item in results.take(8))
                            _TmdbResultRow(
                              result: item,
                              submitting: formState.submitting,
                              onRequest: () => unawaited(
                                _submit(
                                  title: item.title,
                                  tmdbId: item.tmdbId,
                                  posterUrl: item.posterUrl,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          l10n.requestHistoryTitle,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        requestsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => ErrorView(
            message: l10n.genericError(error.toString()),
            onRetry: () => ref.invalidate(profileRequestsProvider),
          ),
          data: (requests) {
            if (requests.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.inbox_outlined,
                        size: 40,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.noRequestsTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.noRequestsSubtitle,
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

            return Column(
              children: [
                for (final req in requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _RequestStatusCard(
                      request: req,
                      matchedMedia: req.status == RequestStatus.available
                          ? findMatchingCatalogMedia(req, catalog)
                          : null,
                      onOpenMedia: (media) {
                        final id = media.id;
                        if (id != null && id.isNotEmpty) {
                          unawaited(
                            context.push(AppRoutes.mediaDetailPath(id)),
                          );
                        }
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _TmdbResultRow extends StatelessWidget {
  const _TmdbResultRow({
    required this.result,
    required this.submitting,
    required this.onRequest,
  });

  final TmdbSearchResult result;
  final bool submitting;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final subtitle = [
      if (result.releaseYear != null) '${result.releaseYear}',
      if (result.overview.isNotEmpty) result.overview,
    ].join(' · ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 44,
          height: 64,
          child: result.posterUrl != null
              ? CachedNetworkImage(
                  imageUrl: result.posterUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => const Icon(Icons.movie_outlined),
                )
              : Container(
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.movie_outlined),
                ),
        ),
      ),
      title: Text(
        result.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: subtitle.isNotEmpty
          ? Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis)
          : null,
      trailing: FilledButton(
        onPressed: submitting ? null : onRequest,
        child: Text(l10n.requestButton),
      ),
    );
  }
}

class _RequestStatusCard extends StatelessWidget {
  const _RequestStatusCard({
    required this.request,
    required this.matchedMedia,
    required this.onOpenMedia,
  });

  final MediaRequest request;
  final Media? matchedMedia;
  final ValueChanged<Media> onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final progressPercent = request.progressPercent;
    final hasPoster =
        request.posterUrl != null &&
        (request.posterUrl!.startsWith('http://') ||
            request.posterUrl!.startsWith('https://'));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 44,
                    height: 64,
                    child: hasPoster
                        ? CachedNetworkImage(
                            imageUrl: request.posterUrl!,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) =>
                                _fallbackIcon(request.type, theme),
                          )
                        : _fallbackIcon(request.type, theme),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Chip(
                            label: Text(
                              request.type == MediaType.movie
                                  ? l10n.mediaTypeMovie
                                  : l10n.mediaTypeSeries,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          _StatusBadge(status: request.status),
                          if (request.status == RequestStatus.inProgress &&
                              progressPercent != null)
                            Text(
                              '$progressPercent %',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (matchedMedia != null) ...[
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    onPressed: () => onOpenMedia(matchedMedia!),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(l10n.openMediaButton),
                  ),
                ],
              ],
            ),
            if (request.status == RequestStatus.inProgress &&
                progressPercent != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (progressPercent.clamp(0, 100)) / 100.0,
                  minHeight: 5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _fallbackIcon(MediaType type, ThemeData theme) {
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Icon(
        type == MediaType.movie ? Icons.movie_outlined : Icons.tv_rounded,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final RequestStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final (label, color) = switch (status) {
      RequestStatus.pending => (l10n.statusPending, Colors.amber),
      RequestStatus.approved => (l10n.statusApproved, Colors.lightBlue),
      RequestStatus.inProgress => (
        l10n.statusInProgress,
        theme.colorScheme.primary,
      ),
      RequestStatus.available => (l10n.statusAvailable, Colors.green),
      RequestStatus.rejected => (l10n.statusRejected, theme.colorScheme.error),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
