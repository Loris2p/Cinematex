import 'media_type.dart';

/// Movie or series document stored in the `media` collection.
final class Media {
  Media({
    this.id,
    required this.type,
    required this.title,
    this.tmdbId,
    required this.overview,
    required this.posterUrl,
    required this.backdropUrl,
    required List<String> allowedProfiles,
    this.filePath,
  }) : allowedProfiles = List<String>.unmodifiable(allowedProfiles);

  /// Firestore document ID.
  final String? id;

  /// Movie or series.
  final MediaType type;

  /// Programme title.
  final String title;

  /// Optional TMDB identifier (null for local non-TMDB videos).
  final int? tmdbId;

  /// Synopsis.
  final String overview;

  /// Poster image URL (may be empty).
  final String posterUrl;

  /// Backdrop image URL (may be empty).
  final String backdropUrl;

  /// List of profile IDs allowed to view this programme.
  final List<String> allowedProfiles;

  /// Freebox disk file path for movies (null for series).
  final String? filePath;

  /// Whether [profileId] is allowed to see this programme.
  bool isAllowedFor(String profileId) => allowedProfiles.contains(profileId);

  Media copyWith({
    String? id,
    MediaType? type,
    String? title,
    int? tmdbId,
    String? overview,
    String? posterUrl,
    String? backdropUrl,
    List<String>? allowedProfiles,
    String? filePath,
  }) {
    return Media(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      tmdbId: tmdbId ?? this.tmdbId,
      overview: overview ?? this.overview,
      posterUrl: posterUrl ?? this.posterUrl,
      backdropUrl: backdropUrl ?? this.backdropUrl,
      allowedProfiles: allowedProfiles ?? this.allowedProfiles,
      filePath: filePath ?? this.filePath,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Media) return false;
    if (other.id != id ||
        other.type != type ||
        other.title != title ||
        other.tmdbId != tmdbId ||
        other.overview != overview ||
        other.posterUrl != posterUrl ||
        other.backdropUrl != backdropUrl ||
        other.filePath != filePath ||
        other.allowedProfiles.length != allowedProfiles.length) {
      return false;
    }
    for (var i = 0; i < allowedProfiles.length; i++) {
      if (other.allowedProfiles[i] != allowedProfiles[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    title,
    tmdbId,
    overview,
    posterUrl,
    backdropUrl,
    Object.hashAll(allowedProfiles),
    filePath,
  );

  @override
  String toString() => 'Media(id: $id, type: ${type.wireValue}, title: $title)';
}
