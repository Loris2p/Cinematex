import 'media_type.dart';

/// Lightweight search result returned by TMDB `/search/movie` or `/search/tv`.
final class TmdbSearchResult {
  const TmdbSearchResult({
    required this.tmdbId,
    required this.type,
    required this.title,
    required this.overview,
    this.posterUrl,
    this.releaseYear,
  });

  /// TMDB numeric identifier.
  final int tmdbId;

  /// Movie or series.
  final MediaType type;

  /// Localized title (movie `title` or TV `name`).
  final String title;

  /// Localized synopsis.
  final String overview;

  /// Full poster URL (e.g. `https://image.tmdb.org/t/p/w500/...`), if available.
  final String? posterUrl;

  /// Optional 4-digit release / first air year.
  final int? releaseYear;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TmdbSearchResult &&
            other.tmdbId == tmdbId &&
            other.type == type &&
            other.title == title &&
            other.overview == overview &&
            other.posterUrl == posterUrl &&
            other.releaseYear == releaseYear);
  }

  @override
  int get hashCode =>
      Object.hash(tmdbId, type, title, overview, posterUrl, releaseYear);

  @override
  String toString() =>
      'TmdbSearchResult(id: $tmdbId, type: ${type.wireValue}, title: $title)';
}
