import 'media_type.dart';

/// Enriched TMDB metadata fetched on demand for the Home Hero Banner.
final class TmdbMediaDetails {
  TmdbMediaDetails({
    required this.tmdbId,
    required this.type,
    this.releaseYear,
    this.voteAverage,
    List<String> genres = const <String>[],
    this.runtimeMinutes,
    this.numberOfSeasons,
    this.logoUrl,
  }) : genres = List<String>.unmodifiable(genres);

  /// TMDB movie or TV identifier.
  final int tmdbId;

  /// Movie or series.
  final MediaType type;

  /// Release year (movie) or first air year (series).
  final int? releaseYear;

  /// TMDB average rating out of 10 (e.g. `8.4`).
  final double? voteAverage;

  /// Localized genre names (e.g. `['Science-Fiction', 'Thriller']`).
  final List<String> genres;

  /// Movie runtime in minutes (null for series or unknown).
  final int? runtimeMinutes;

  /// Number of seasons (null for movies or unknown).
  final int? numberOfSeasons;

  /// Optional transparent title logo image URL (`w500` raster PNG/JPG).
  final String? logoUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! TmdbMediaDetails) return false;
    if (other.tmdbId != tmdbId ||
        other.type != type ||
        other.releaseYear != releaseYear ||
        other.voteAverage != voteAverage ||
        other.runtimeMinutes != runtimeMinutes ||
        other.numberOfSeasons != numberOfSeasons ||
        other.logoUrl != logoUrl ||
        other.genres.length != genres.length) {
      return false;
    }
    for (var i = 0; i < genres.length; i++) {
      if (other.genres[i] != genres[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    tmdbId,
    type,
    releaseYear,
    voteAverage,
    Object.hashAll(genres),
    runtimeMinutes,
    numberOfSeasons,
    logoUrl,
  );

  @override
  String toString() =>
      'TmdbMediaDetails(tmdbId: $tmdbId, type: ${type.wireValue}, '
      'year: $releaseYear, rating: $voteAverage)';
}
