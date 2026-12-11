import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// [TokenStorage] implementation backed by `flutter_secure_storage`.
final class SecureTokenStorage implements TokenStorage {
  SecureTokenStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _refreshTokenKey = 'cinematex_firebase_refresh_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readRefreshToken() async {
    return _storage.read(key: _refreshTokenKey);
  }

  @override
  Future<void> saveRefreshToken(String refreshToken) async {
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
  }

  @override
  Future<void> clearRefreshToken() async {
    await _storage.delete(key: _refreshTokenKey);
  }
}
