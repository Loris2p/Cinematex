import 'package:cinematex_core/cinematex_core.dart';

/// Parameters passed to open the video player route.
final class PlaybackRequest {
  PlaybackRequest({
    required this.media,
    this.episode,
    List<Episode> episodes = const [],
    this.startPositionSec = 0,
  }) : episodes = List<Episode>.unmodifiable(episodes);

  final Media media;
  final Episode? episode;
  final List<Episode> episodes;
  final int startPositionSec;

  /// Raw Freebox disk path (or URL) to stream.
  String? get filePath => episode?.filePath ?? media.filePath;
}

/// Pure Dart helpers for playback progress thresholds, next-episode lookup
/// and ISO language code matching against embedded `media_kit` tracks.
final class PlayerProgressTracker {
  const PlayerProgressTracker._();

  /// Periodic Firestore progress save interval (preserves Spark free quota).
  static const Duration saveInterval = Duration(seconds: 20);

  /// Ratio at which an item is considered watched (`95%`).
  static const double completionThreshold = 0.95;

  /// Remaining seconds before end of playback to show the next-episode prompt
  /// for standard-length videos (`>= 120s`).
  static const int nextEpisodeRemainingSec = 45;

  /// Minimum duration in seconds to use [nextEpisodeRemainingSec] instead of
  /// [nextEpisodeShortVideoThreshold].
  static const int nextEpisodeMinDurationSec = 120;

  /// Ratio at which the next-episode prompt appears for short videos (`97%`).
  static const double nextEpisodeShortVideoThreshold = 0.97;

  /// Returns `true` when playback has reached [completionThreshold].
  static bool isCompleted({
    required int positionSec,
    required int durationSec,
  }) {
    if (durationSec <= 0 || positionSec <= 0) return false;
    return (positionSec / durationSec) >= completionThreshold;
  }

  /// Returns `true` when playback is close enough to the end to offer the
  /// next-episode prompt (last 45s for standard videos, >= 97% for short ones).
  static bool shouldShowNextEpisodePrompt({
    required int positionSec,
    required int durationSec,
  }) {
    if (durationSec <= 0 || positionSec <= 0) return false;
    if (durationSec >= nextEpisodeMinDurationSec) {
      return (durationSec - positionSec) <= nextEpisodeRemainingSec;
    }
    return (positionSec / durationSec) >= nextEpisodeShortVideoThreshold;
  }

  /// Finds the next episode after [currentEpisode] in sorted [episodes].
  static Episode? findNextEpisode({
    required Episode? currentEpisode,
    required List<Episode> episodes,
  }) {
    if (currentEpisode == null || episodes.isEmpty) return null;
    final sorted = [...episodes]..sort();
    for (var i = 0; i < sorted.length; i++) {
      final candidate = sorted[i];
      final sameId =
          currentEpisode.id != null && candidate.id == currentEpisode.id;
      final sameNumbers =
          candidate.season == currentEpisode.season &&
          candidate.episode == currentEpisode.episode;
      if (sameId || sameNumbers) {
        return (i + 1 < sorted.length) ? sorted[i + 1] : null;
      }
    }
    return null;
  }

  /// Checks whether a track's [trackLanguage] or [trackTitle] matches a
  /// profile's preferred language code (e.g. `fr` matches `fr`/`fra`/`fre`/`french`).
  static bool matchesLanguage({
    required String? preferredLang,
    String? trackLanguage,
    String? trackTitle,
  }) {
    if (preferredLang == null || preferredLang.trim().isEmpty) return false;
    final pref = preferredLang.trim().toLowerCase();
    final aliases = _languageAliases[pref] ?? {pref};

    final lang = trackLanguage?.trim().toLowerCase() ?? '';
    if (lang.isNotEmpty) {
      if (aliases.contains(lang)) return true;
      for (final alias in aliases) {
        if (lang.startsWith('$alias-') || lang.startsWith('${alias}_')) {
          return true;
        }
      }
    }

    final title = trackTitle?.trim().toLowerCase() ?? '';
    if (title.isNotEmpty) {
      for (final alias in aliases) {
        if (title == alias || title.contains(alias)) return true;
      }
    }
    return false;
  }

  static const Map<String, Set<String>> _languageAliases = {
    'fr': {'fr', 'fra', 'fre', 'french', 'français', 'francais', 'vf', 'vff'},
    'en': {'en', 'eng', 'english', 'anglais', 'vo'},
    'es': {'es', 'spa', 'spanish', 'espagnol', 'español'},
    'de': {'de', 'deu', 'ger', 'german', 'allemand', 'deutsch'},
    'it': {'it', 'ita', 'italian', 'italien', 'italiano'},
    'ja': {'ja', 'jpn', 'japanese', 'japonais'},
  };
}
