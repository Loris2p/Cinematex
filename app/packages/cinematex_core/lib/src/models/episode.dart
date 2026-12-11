/// Episode document stored in the `media/{mediaId}/episodes` subcollection.
final class Episode implements Comparable<Episode> {
  const Episode({
    this.id,
    required this.season,
    required this.episode,
    required this.title,
    required this.filePath,
  });

  /// Firestore document ID.
  final String? id;

  /// Season number (0 for specials).
  final int season;

  /// Episode number within the season.
  final int episode;

  /// Episode title.
  final String title;

  /// Freebox disk file path for this episode.
  final String filePath;

  Episode copyWith({
    String? id,
    int? season,
    int? episode,
    String? title,
    String? filePath,
  }) {
    return Episode(
      id: id ?? this.id,
      season: season ?? this.season,
      episode: episode ?? this.episode,
      title: title ?? this.title,
      filePath: filePath ?? this.filePath,
    );
  }

  @override
  int compareTo(Episode other) {
    final seasonCmp = season.compareTo(other.season);
    if (seasonCmp != 0) return seasonCmp;
    return episode.compareTo(other.episode);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Episode &&
            other.id == id &&
            other.season == season &&
            other.episode == episode &&
            other.title == title &&
            other.filePath == filePath);
  }

  @override
  int get hashCode => Object.hash(id, season, episode, title, filePath);

  @override
  String toString() =>
      'Episode(id: $id, S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}: $title)';
}
