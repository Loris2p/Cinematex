import '../errors.dart';

/// Type of programme stored in `media` or `requests`.
enum MediaType {
  movie('movie'),
  series('series');

  const MediaType(this.wireValue);

  /// Wire string stored in Firestore (`"movie"` | `"series"`).
  final String wireValue;

  /// Parses a Firestore wire string into a [MediaType].
  static MediaType fromWire(String value) {
    return switch (value) {
      'movie' => MediaType.movie,
      'series' => MediaType.series,
      _ => throw FirestoreException('Unknown MediaType: $value'),
    };
  }
}
