import '../errors.dart';

/// Lifecycle status of a programme request in `requests`.
enum RequestStatus {
  pending('pending'),
  approved('approved'),
  inProgress('in_progress'),
  available('available'),
  rejected('rejected');

  const RequestStatus(this.wireValue);

  /// Wire string stored in Firestore.
  final String wireValue;

  /// Parses a Firestore wire string into a [RequestStatus].
  static RequestStatus fromWire(String value) {
    return switch (value) {
      'pending' => RequestStatus.pending,
      'approved' => RequestStatus.approved,
      'in_progress' => RequestStatus.inProgress,
      'available' => RequestStatus.available,
      'rejected' => RequestStatus.rejected,
      _ => throw FirestoreException('Unknown RequestStatus: $value'),
    };
  }
}
