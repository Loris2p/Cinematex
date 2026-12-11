import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../errors.dart';
import 'token_storage.dart';

/// Active Firebase Auth session held in memory.
final class AuthSession {
  const AuthSession({
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
    this.localId,
    this.email,
  });

  /// Short-lived JWT sent in `Authorization: Bearer <idToken>`.
  final String idToken;

  /// Long-lived refresh token persisted via [TokenStorage].
  final String refreshToken;

  /// UTC expiration timestamp of [idToken].
  final DateTime expiresAt;

  /// Optional Firebase user UID (`localId` / `user_id`).
  final String? localId;

  /// Optional user email (available after `signInWithPassword`).
  final String? email;

  /// Whether [idToken] is expired or within [leeway] of expiring.
  bool isExpiringSoon(
    DateTime now, {
    Duration leeway = const Duration(seconds: 60),
  }) {
    return !expiresAt.isAfter(now.add(leeway));
  }
}

/// Firebase Authentication REST client (Email/Password + Secure Token refresh).
final class FirebaseAuthClient {
  FirebaseAuthClient({
    required this._webApiKey,
    required this._tokenStorage,
    required this._httpClient,
    this._timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
    Uri? identityToolkitBaseUri,
    Uri? secureTokenBaseUri,
  }) : _clock = clock ?? _utcNow,
       _identityToolkitBaseUri =
           identityToolkitBaseUri ??
           Uri.parse('https://identitytoolkit.googleapis.com'),
       _secureTokenBaseUri =
           secureTokenBaseUri ??
           Uri.parse('https://securetoken.googleapis.com');

  final String _webApiKey;
  final TokenStorage _tokenStorage;
  final http.Client _httpClient;
  final Duration _timeout;
  final DateTime Function() _clock;
  final Uri _identityToolkitBaseUri;
  final Uri _secureTokenBaseUri;

  AuthSession? _session;

  /// Currently cached in-memory session, if any.
  AuthSession? get currentSession => _session;

  /// Signs in using Firebase Email/Password authentication and persists
  /// the resulting `refreshToken` into [TokenStorage].
  Future<AuthSession> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final uri = _identityToolkitBaseUri.replace(
      path: '/v1/accounts:signInWithPassword',
      queryParameters: {'key': _webApiKey},
    );

    final response = await _postJson(uri, {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });

    final idToken = _requireString(response, 'idToken');
    final refreshToken = _requireString(response, 'refreshToken');
    final expiresInSec = _parseExpiresIn(response['expiresIn']);

    final session = AuthSession(
      idToken: idToken,
      refreshToken: refreshToken,
      expiresAt: _clock().add(Duration(seconds: expiresInSec)),
      localId: response['localId'] as String?,
      email: response['email'] as String?,
    );

    _session = session;
    await _saveRefreshToken(refreshToken);
    return session;
  }

  /// Restores a session from the persisted `refreshToken`, if present.
  ///
  /// Returns `null` when no refresh token is stored.
  Future<AuthSession?> restoreSession() async {
    final storedToken = await _readRefreshToken();
    if (storedToken == null || storedToken.isEmpty) {
      return null;
    }
    return refreshIdToken(refreshToken: storedToken);
  }

  /// Exchanges a Firebase `refreshToken` for a fresh `idToken`.
  Future<AuthSession> refreshIdToken({String? refreshToken}) async {
    final tokenToUse =
        refreshToken ?? _session?.refreshToken ?? await _readRefreshToken();
    if (tokenToUse == null || tokenToUse.isEmpty) {
      throw const AuthException(
        'No Firebase refresh token available. Please sign in.',
        code: 'NO_REFRESH_TOKEN',
      );
    }

    final uri = _secureTokenBaseUri.replace(
      path: '/v1/token',
      queryParameters: {'key': _webApiKey},
    );

    final response = await _postJson(uri, {
      'grant_type': 'refresh_token',
      'refresh_token': tokenToUse,
    });

    final idToken = _requireString(response, 'id_token');
    final newRefreshToken = _requireString(response, 'refresh_token');
    final expiresInSec = _parseExpiresIn(response['expires_in']);

    final session = AuthSession(
      idToken: idToken,
      refreshToken: newRefreshToken,
      expiresAt: _clock().add(Duration(seconds: expiresInSec)),
      localId: response['user_id'] as String? ?? _session?.localId,
      email: _session?.email,
    );

    _session = session;
    await _saveRefreshToken(newRefreshToken);
    return session;
  }

  /// Returns a valid `idToken`, proactively refreshing it if missing or
  /// within 60 seconds of expiry.
  Future<String> getValidIdToken() async {
    final current = _session;
    if (current != null && !current.isExpiringSoon(_clock())) {
      return current.idToken;
    }
    final refreshed = await refreshIdToken();
    return refreshed.idToken;
  }

  /// Clears both the in-memory session and the persisted refresh token.
  Future<void> signOut() async {
    _session = null;
    try {
      await _tokenStorage.clearRefreshToken();
    } on Object catch (e) {
      throw StorageException('Failed to clear refresh token', cause: e);
    }
  }

  Future<String?> _readRefreshToken() async {
    try {
      return await _tokenStorage.readRefreshToken();
    } on Object catch (e) {
      throw StorageException('Failed to read refresh token', cause: e);
    }
  }

  Future<void> _saveRefreshToken(String token) async {
    try {
      await _tokenStorage.saveRefreshToken(token);
    } on Object catch (e) {
      throw StorageException('Failed to save refresh token', cause: e);
    }
  }

  Future<Map<String, Object?>> _postJson(
    Uri uri,
    Map<String, Object?> payload,
  ) async {
    final http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(_timeout);
    } on TimeoutException catch (e) {
      throw NetworkException('Firebase Auth request timed out', cause: e);
    } on Object catch (e) {
      throw NetworkException('Firebase Auth request failed', cause: e);
    }

    final decoded = _decodeJsonMap(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errorObj = decoded?['error'];
      final errorMessage = errorObj is Map<String, Object?>
          ? errorObj['message'] as String?
          : null;
      throw AuthException(
        errorMessage ?? 'Firebase Auth failed (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
        code: errorMessage,
      );
    }

    if (decoded == null) {
      throw AuthException(
        'Invalid JSON response from Firebase Auth',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  static Map<String, Object?>? _decodeJsonMap(String body) {
    if (body.isEmpty) return null;
    try {
      final raw = jsonDecode(body);
      if (raw is Map<String, Object?>) {
        return raw;
      }
      return null;
    } on FormatException {
      return null;
    }
  }

  static String _requireString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is String && value.isNotEmpty) {
      return value;
    }
    throw AuthException('Missing required field "$key" in Firebase Auth reply');
  }

  static int _parseExpiresIn(Object? raw) {
    if (raw is int) return raw;
    if (raw is String) {
      final parsed = int.tryParse(raw);
      if (parsed != null) return parsed;
    }
    return 3600;
  }

  static DateTime _utcNow() => DateTime.now().toUtc();
}
