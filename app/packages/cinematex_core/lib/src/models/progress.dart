/// Playback progress document stored in the `progress` collection.
///
/// Document ID convention:
/// - Movie: `{profileId}_{mediaId}`
/// - Episode: `{profileId}_{episodeId}`
final class Progress {
  const Progress({
    this.id,
    required this.profileId,
    required this.mediaId,
    this.episodeId,
    required this.positionSec,
    required this.durationSec,
    required this.completed,
    required this.updatedAt,
  });

  /// Firestore document ID.
  final String? id;

  /// Profile that watched this item.
  final String profileId;

  /// Parent media ID.
  final String mediaId;

  /// Optional episode ID (for series).
  final String? episodeId;

  /// Last playback position in seconds.
  final int positionSec;

  /// Total duration in seconds.
  final int durationSec;

  /// Whether playback reached completion threshold (~90-95%).
  final bool completed;

  /// Last save timestamp (UTC).
  final DateTime updatedAt;

  /// Builds the deterministic Firestore document ID for a movie or episode.
  static String documentId({
    required String profileId,
    required String mediaId,
    String? episodeId,
  }) {
    final target = (episodeId != null && episodeId.isNotEmpty)
        ? episodeId
        : mediaId;
    return '${profileId}_$target';
  }

  /// Normalized completion ratio in `[0.0, 1.0]`.
  double get ratio {
    if (durationSec <= 0) return 0;
    final value = positionSec / durationSec;
    if (value < 0) return 0;
    if (value > 1) return 1;
    return value;
  }

  Progress copyWith({
    String? id,
    String? profileId,
    String? mediaId,
    String? episodeId,
    int? positionSec,
    int? durationSec,
    bool? completed,
    DateTime? updatedAt,
  }) {
    return Progress(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      mediaId: mediaId ?? this.mediaId,
      episodeId: episodeId ?? this.episodeId,
      positionSec: positionSec ?? this.positionSec,
      durationSec: durationSec ?? this.durationSec,
      completed: completed ?? this.completed,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Progress &&
            other.id == id &&
            other.profileId == profileId &&
            other.mediaId == mediaId &&
            other.episodeId == episodeId &&
            other.positionSec == positionSec &&
            other.durationSec == durationSec &&
            other.completed == completed &&
            other.updatedAt.isAtSameMomentAs(updatedAt));
  }

  @override
  int get hashCode => Object.hash(
    id,
    profileId,
    mediaId,
    episodeId,
    positionSec,
    durationSec,
    completed,
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'Progress(id: $id, position: $positionSec/$durationSec, completed: $completed)';
}
