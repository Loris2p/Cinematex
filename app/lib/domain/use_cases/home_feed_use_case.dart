import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/progress_repository.dart';

/// Pairs a [Media] item with its most recent incomplete [Progress].
final class ContinueWatchingItem {
  const ContinueWatchingItem({required this.media, required this.progress});

  final Media media;
  final Progress progress;
}

/// Immutable domain snapshot rendered by the Home screen.
final class HomeFeed {
  HomeFeed({
    List<Media>? featuredItems,
    Media? featured,
    required List<ContinueWatchingItem> continueWatching,
    required List<Media> movies,
    required List<Media> series,
    required Map<String, Progress> progressByMediaId,
  }) : featuredItems = List<Media>.unmodifiable(
         featuredItems ?? (featured != null ? <Media>[featured] : const []),
       ),
       continueWatching = List<ContinueWatchingItem>.unmodifiable(
         continueWatching,
       ),
       movies = List<Media>.unmodifiable(movies),
       series = List<Media>.unmodifiable(series),
       progressByMediaId = Map<String, Progress>.unmodifiable(
         progressByMediaId,
       );

  /// Featured items displayed in the Hero Banner carousel (up to 5 items).
  final List<Media> featuredItems;

  /// Primary featured item (first entry in [featuredItems]).
  Media? get featured => featuredItems.isNotEmpty ? featuredItems.first : null;

  /// In-progress items (`completed == false`) sorted by `updatedAt` desc.
  final List<ContinueWatchingItem> continueWatching;

  /// Movies allowed for the active profile.
  final List<Media> movies;

  /// Series allowed for the active profile.
  final List<Media> series;

  /// Most recent progress entry per `mediaId` (for poster progress bars).
  final Map<String, Progress> progressByMediaId;

  /// All media items in the catalog.
  List<Media> get allMedia => [...movies, ...series];

  /// Whether the active profile has no visible media at all.
  bool get isEmpty => movies.isEmpty && series.isEmpty;

  /// Filters all media locally by title or overview.
  List<Media> search(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const <Media>[];
    return allMedia
        .where(
          (item) =>
              item.title.toLowerCase().contains(normalized) ||
              item.overview.toLowerCase().contains(normalized),
        )
        .toList(growable: false);
  }
}

/// Domain Use Case combining [CatalogRepository] and [ProgressRepository]
/// into a clean [HomeFeed] snapshot for the active profile.
final class HomeFeedUseCase {
  const HomeFeedUseCase({
    required this._catalogRepository,
    required this._progressRepository,
  });

  final CatalogRepository _catalogRepository;
  final ProgressRepository _progressRepository;

  /// Loads catalog and playback progress in parallel and builds [HomeFeed].
  Future<HomeFeed> execute(String profileId) async {
    final results = await Future.wait<Object>([
      _catalogRepository.fetchCatalogForProfile(profileId),
      _progressRepository.fetchProgressForProfile(profileId),
    ]);

    final catalog = results[0] as List<Media>;
    final progressEntries = results[1] as List<Progress>;

    return buildFeed(catalog: catalog, progressEntries: progressEntries);
  }

  /// Pure synchronous feed builder (easy to unit-test deterministically).
  HomeFeed buildFeed({
    required List<Media> catalog,
    required List<Progress> progressEntries,
  }) {
    final mediaById = <String, Media>{
      for (final item in catalog)
        if (item.id != null) item.id!: item,
    };

    final sortedProgress = [...progressEntries]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final progressByMediaId = <String, Progress>{};
    final continueWatching = <ContinueWatchingItem>[];
    final seenContinueIds = <String>{};

    for (final entry in sortedProgress) {
      final media = mediaById[entry.mediaId];
      if (media == null) continue;

      progressByMediaId.putIfAbsent(entry.mediaId, () => entry);

      if (!entry.completed &&
          entry.positionSec > 0 &&
          seenContinueIds.add(entry.mediaId)) {
        continueWatching.add(
          ContinueWatchingItem(media: media, progress: entry),
        );
      }
    }

    final movies = catalog.where((m) => m.type == MediaType.movie).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final series = catalog.where((m) => m.type == MediaType.series).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    final featuredItems = _pickFeaturedItems(
      continueWatching: continueWatching,
      catalog: catalog,
    );

    return HomeFeed(
      featuredItems: featuredItems,
      continueWatching: continueWatching,
      movies: movies,
      series: series,
      progressByMediaId: progressByMediaId,
    );
  }

  static List<Media> _pickFeaturedItems({
    required List<ContinueWatchingItem> continueWatching,
    required List<Media> catalog,
    int maxItems = 5,
  }) {
    final picked = <Media>[];
    final seenIds = <String>{};

    bool addIfNew(Media media) {
      final key = media.id ?? '${media.type.wireValue}:${media.title}';
      if (!seenIds.add(key)) return false;
      picked.add(media);
      return picked.length >= maxItems;
    }

    for (final item in continueWatching) {
      if (item.media.backdropUrl.isNotEmpty && addIfNew(item.media)) {
        return picked;
      }
    }
    for (final media in catalog) {
      if (media.backdropUrl.isNotEmpty && addIfNew(media)) {
        return picked;
      }
    }
    if (picked.isEmpty && catalog.isNotEmpty) {
      picked.add(catalog.first);
    }
    return picked;
  }
}

final homeFeedUseCaseProvider = Provider<HomeFeedUseCase>((ref) {
  return HomeFeedUseCase(
    catalogRepository: ref.watch(catalogRepositoryProvider),
    progressRepository: ref.watch(progressRepositoryProvider),
  );
});
