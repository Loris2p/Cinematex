/// Typed exception hierarchy for `cinematex_core`.
sealed class CinematexException implements Exception {
  const CinematexException(this.message, {this.statusCode, this.cause});

  /// Human-readable diagnostic message.
  final String message;

  /// Optional HTTP status code associated with the error.
  final int? statusCode;

  /// Optional underlying cause.
  final Object? cause;

  @override
  String toString() {
    final code = statusCode != null ? ' (HTTP $statusCode)' : '';
    return '$runtimeType$code: $message';
  }
}

/// Raised when Firebase Authentication fails or credentials are invalid/missing.
final class AuthException extends CinematexException {
  const AuthException(
    super.message, {
    super.statusCode,
    this.code,
    super.cause,
  });

  /// Firebase Auth error code when available (e.g. `INVALID_LOGIN_CREDENTIALS`).
  final String? code;
}

/// Raised when Cloud Firestore REST returns an error or invalid document payload.
final class FirestoreException extends CinematexException {
  const FirestoreException(super.message, {super.statusCode, super.cause});
}

/// Raised when TMDB v3 search API returns an error or invalid payload.
final class TmdbException extends CinematexException {
  const TmdbException(super.message, {super.statusCode, super.cause});
}

/// Raised on transport-level network failures or timeouts.
final class NetworkException extends CinematexException {
  const NetworkException(super.message, {super.statusCode, super.cause});
}

/// Raised when reading or writing local token/configuration storage fails.
final class StorageException extends CinematexException {
  const StorageException(super.message, {super.cause});
}
