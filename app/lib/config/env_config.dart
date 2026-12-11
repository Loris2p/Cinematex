/// Compile-time environment configuration injected via
/// `--dart-define-from-file=../.env`.
final class EnvConfig {
  const EnvConfig._();

  /// Firebase project identifier (`FIREBASE_PROJECT_ID`).
  static const String firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );

  /// Firebase Web API key (`FIREBASE_WEB_API_KEY`).
  static const String firebaseWebApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
  );

  /// Optional TMDB v3 read access token (`TMDB_READING_TOKEN`) for requests search.
  static const String tmdbReadingToken = String.fromEnvironment(
    'TMDB_READING_TOKEN',
  );

  /// Whether mandatory Firebase configuration values are provided.
  static bool get isFirebaseConfigured =>
      firebaseProjectId.isNotEmpty && firebaseWebApiKey.isNotEmpty;

  /// Whether TMDB search is enabled for programme requests.
  static bool get isTmdbConfigured => tmdbReadingToken.isNotEmpty;
}
