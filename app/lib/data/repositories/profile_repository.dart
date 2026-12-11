import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_preferences_storage.dart';
import '../services/core_providers.dart';

/// Repository for reading household profiles from Firestore and persisting the
/// locally selected active profile ID.
final class ProfileRepository {
  ProfileRepository({
    required this._firestoreClient,
    required this._preferencesStorage,
  });

  final FirestoreClient _firestoreClient;
  final AppPreferencesStorage _preferencesStorage;

  /// Fetches all profiles from Firestore (`profiles` collection).
  Future<List<Profile>> fetchProfiles() => _firestoreClient.listProfiles();

  /// Reads the last selected profile ID from local preferences.
  Future<String?> readSavedProfileId() =>
      _preferencesStorage.readActiveProfileId();

  /// Persists the selected profile ID locally.
  Future<void> saveActiveProfileId(String profileId) =>
      _preferencesStorage.saveActiveProfileId(profileId);

  /// Clears the locally selected profile ID.
  Future<void> clearActiveProfileId() =>
      _preferencesStorage.clearActiveProfileId();
}

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(
    firestoreClient: ref.watch(firestoreClientProvider),
    preferencesStorage: ref.watch(appPreferencesStorageProvider),
  );
});
