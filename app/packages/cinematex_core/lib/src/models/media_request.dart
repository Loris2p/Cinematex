import 'media_type.dart';
import 'request_status.dart';

/// Programme request document stored in the `requests` collection.
final class MediaRequest {
  const MediaRequest({
    this.id,
    required this.profileId,
    this.tmdbId,
    required this.type,
    required this.title,
    this.posterUrl,
    required this.status,
    this.progressPercent,
    this.createdAt,
  });

  /// Firestore document ID.
  final String? id;

  /// Profile that submitted this request.
  final String profileId;

  /// Optional TMDB ID when selected from TMDB search.
  final int? tmdbId;

  /// Movie or series.
  final MediaType type;

  /// Requested title.
  final String title;

  /// Optional poster URL.
  final String? posterUrl;

  /// Current request lifecycle status.
  final RequestStatus status;

  /// Optional preparation progress percentage (`0..100`) when [status] is `inProgress`.
  final int? progressPercent;

  /// Optional creation timestamp (UTC).
  final DateTime? createdAt;

  MediaRequest copyWith({
    String? id,
    String? profileId,
    int? tmdbId,
    MediaType? type,
    String? title,
    String? posterUrl,
    RequestStatus? status,
    int? progressPercent,
    DateTime? createdAt,
  }) {
    return MediaRequest(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      tmdbId: tmdbId ?? this.tmdbId,
      type: type ?? this.type,
      title: title ?? this.title,
      posterUrl: posterUrl ?? this.posterUrl,
      status: status ?? this.status,
      progressPercent: progressPercent ?? this.progressPercent,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MediaRequest &&
            other.id == id &&
            other.profileId == profileId &&
            other.tmdbId == tmdbId &&
            other.type == type &&
            other.title == title &&
            other.posterUrl == posterUrl &&
            other.status == status &&
            other.progressPercent == progressPercent &&
            _sameDateTime(other.createdAt, createdAt));
  }

  @override
  int get hashCode => Object.hash(
    id,
    profileId,
    tmdbId,
    type,
    title,
    posterUrl,
    status,
    progressPercent,
    createdAt?.toUtc(),
  );

  static bool _sameDateTime(DateTime? a, DateTime? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.isAtSameMomentAs(b);
  }

  @override
  String toString() =>
      'MediaRequest(id: $id, type: ${type.wireValue}, title: $title, status: ${status.wireValue})';
}
