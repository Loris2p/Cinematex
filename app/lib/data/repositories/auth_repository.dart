import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_preferences_storage.dart';
import '../services/core_providers.dart';

/// Repository managing Firebase Client/Family authentication state and session persistence.
final class AuthRepository {
  AuthRepository({
    required this._authClient,
    required this._preferencesStorage,
  });

  final FirebaseAuthClient _authClient;
  final AppPreferencesStorage _preferencesStorage;

  /// Restores an existing session from secure storage, or returns `null`.
  Future<AuthSession?> restoreSession() async {
    return _authClient.restoreSession();
  }

  /// Signs in with Firebase Email/Password.
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    return _authClient.signInWithPassword(email: email, password: password);
  }

  /// Signs out and clears refresh token, active profile, and default profile.
  Future<void> signOut() async {
    await _authClient.signOut();
    await _preferencesStorage.clearActiveProfileId();
    await _preferencesStorage.saveDefaultProfileId(null);
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    authClient: ref.watch(firebaseAuthClientProvider),
    preferencesStorage: ref.watch(appPreferencesStorageProvider),
  );
});
