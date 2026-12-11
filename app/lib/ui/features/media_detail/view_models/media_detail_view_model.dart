import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/repositories/catalog_repository.dart';
import '../../../../data/repositories/progress_repository.dart';
import '../../profiles/view_models/profiles_view_model.dart';

/// Formats a playback position in seconds as `MM:SS` or `H:MM:SS`.
String formatPlaybackTime(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final seconds = safe % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

/// Formats an episode code like `S01E02`.
String formatEpisodeCode(Episode episode) {
  final s = episode.season.toString().padLeft(2, '0');
  final e = episode.episode.toString().padLeft(2, '0');
  return 'S${s}E$e';
}

/// Immutable UI snapshot for [MediaDetailView].
final class MediaDetailState {
  MediaDetailState({
    required this.media,
    required List<Episode> episodes,
    this.movieProgress,
    required Map<String, Progress> progressByEpisodeId,
  }) : episodes = List<Episode>.unmodifiable(episodes),
       progressByEpisodeId = Map<String, Progress>.unmodifiable(
         progressByEpisodeId,
       );

  final Media media;
  final List<Episode> episodes;
  final Progress? movieProgress;
  final Map<String, Progress> progressByEpisodeId;

  /// Distinct sorted season numbers available for this series.
  List<int> get seasons {
    final unique = <int>{for (final ep in episodes) ep.season}.toList()..sort();
    return List<int>.unmodifiable(unique);
  }

  /// Episodes belonging to [season], sorted by episode number.
  List<Episode> episodesForSeason(int season) {
    return episodes.where((ep) => ep.season == season).toList(growable: false);
  }

  /// Best episode to launch from the primary CTA button of a series:
  /// 1. Most recently watched incomplete episode
  /// 2. Next unwatched episode in order
  /// 3. First episode
  Episode? get primaryEpisode {
    if (episodes.isEmpty) return null;

    Episode? recentInProgress;
    DateTime? latestUpdate;

    for (final ep in episodes) {
      final epId = ep.id;
      if (epId == null) continue;
      final prog = progressByEpisodeId[epId];
      if (prog != null && !prog.completed && prog.positionSec > 0) {
        if (latestUpdate == null || prog.updatedAt.isAfter(latestUpdate)) {
          latestUpdate = prog.updatedAt;
          recentInProgress = ep;
        }
      }
    }
    if (recentInProgress != null) return recentInProgress;

    for (final ep in episodes) {
      final epId = ep.id;
      final prog = epId != null ? progressByEpisodeId[epId] : null;
      if (prog == null || !prog.completed) {
        return ep;
      }
    }

    return episodes.first;
  }

  /// Progress associated with [primaryEpisode], if any.
  Progress? get primaryEpisodeProgress {
    final epId = primaryEpisode?.id;
    if (epId == null) return null;
    return progressByEpisodeId[epId];
  }
}

/// Loads full details, episodes (for series) and active profile progress
/// for a given `mediaId`.
final mediaDetailProvider = FutureProvider.family<MediaDetailState?, String>((
  ref,
  mediaId,
) async {
  final catalogRepo = ref.watch(catalogRepositoryProvider);
  final progressRepo = ref.watch(progressRepositoryProvider);
  final activeProfile = ref.watch(activeProfileViewModelProvider).asData?.value;
  final profileId = activeProfile?.id;

  final media = await catalogRepo.fetchMediaById(mediaId);
  if (media == null) return null;

  final episodesFuture = media.type == MediaType.series
      ? catalogRepo.fetchEpisodes(mediaId)
      : Future<List<Episode>>.value(const <Episode>[]);
  final progressFuture = (profileId != null && profileId.isNotEmpty)
      ? progressRepo.fetchProgressForProfile(profileId)
      : Future<List<Progress>>.value(const <Progress>[]);

  final results = await Future.wait<Object>([episodesFuture, progressFuture]);
  final episodes = results[0] as List<Episode>;
  final allProgress = results[1] as List<Progress>;

  Progress? movieProgress;
  final progressByEpisodeId = <String, Progress>{};

  for (final entry in allProgress) {
    if (entry.mediaId != mediaId) continue;
    final epId = entry.episodeId;
    if (epId != null && epId.isNotEmpty) {
      progressByEpisodeId.putIfAbsent(epId, () => entry);
    } else {
      movieProgress ??= entry;
    }
  }

  return MediaDetailState(
    media: media,
    episodes: episodes,
    movieProgress: movieProgress,
    progressByEpisodeId: progressByEpisodeId,
  );
});
