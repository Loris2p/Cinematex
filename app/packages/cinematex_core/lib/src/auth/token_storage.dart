/// Abstraction for persisting the Firebase Auth `refreshToken`.
///
/// Implemented with `flutter_secure_storage` in the Flutter app,
/// a `0600` file in a Dart CLI, or [MemoryTokenStorage] in unit tests.
abstract interface class TokenStorage {
  /// Returns the stored refresh token, or `null` if none is saved.
  Future<String?> readRefreshToken();

  /// Persists the refresh token securely.
  Future<void> saveRefreshToken(String refreshToken);

  /// Removes any persisted refresh token.
  Future<void> clearRefreshToken();
}

/// In-memory [TokenStorage] implementation for unit tests and ephemeral runs.
final class MemoryTokenStorage implements TokenStorage {
  MemoryTokenStorage({String? initialRefreshToken})
    : _refreshToken = initialRefreshToken;

  String? _refreshToken;

  @override
  Future<String?> readRefreshToken() async => _refreshToken;

  @override
  Future<void> saveRefreshToken(String refreshToken) async {
    _refreshToken = refreshToken;
  }

  @override
  Future<void> clearRefreshToken() async {
    _refreshToken = null;
  }
}
