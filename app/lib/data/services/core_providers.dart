import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/env_config.dart';
import 'app_preferences_storage.dart';
import 'secure_token_storage.dart';

/// Shared HTTP client disposed when the Riverpod container shuts down.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Secure storage for the Firebase Auth `refreshToken`.
final tokenStorageProvider = Provider<TokenStorage>((ref) {
  return SecureTokenStorage();
});

/// Non-sensitive local preferences storage.
final appPreferencesStorageProvider = Provider<AppPreferencesStorage>((ref) {
  return AppPreferencesStorage();
});

/// Firebase Authentication REST client.
final firebaseAuthClientProvider = Provider<FirebaseAuthClient>((ref) {
  return FirebaseAuthClient(
    webApiKey: EnvConfig.firebaseWebApiKey,
    tokenStorage: ref.watch(tokenStorageProvider),
    httpClient: ref.watch(httpClientProvider),
  );
});

/// Cloud Firestore REST v1 client.
final firestoreClientProvider = Provider<FirestoreClient>((ref) {
  return FirestoreClient(
    projectId: EnvConfig.firebaseProjectId,
    authClient: ref.watch(firebaseAuthClientProvider),
    httpClient: ref.watch(httpClientProvider),
  );
});

/// Optional TMDB v3 search client for programme requests.
final tmdbSearchClientProvider = Provider<TmdbSearchClient>((ref) {
  return TmdbSearchClient(
    readingToken: EnvConfig.tmdbReadingToken,
    httpClient: ref.watch(httpClientProvider),
  );
});
