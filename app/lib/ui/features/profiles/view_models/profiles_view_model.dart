import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/repositories/profile_repository.dart';
import '../../auth/view_models/auth_view_model.dart';

/// Loads all household profiles from Firestore (`profiles` collection).
final profilesProvider = FutureProvider<List<Profile>>((ref) async {
  final authState = ref.watch(authViewModelProvider);
  if (authState.asData?.value != AuthStatus.authenticated) {
    return const <Profile>[];
  }
  final repo = ref.watch(profileRepositoryProvider);
  return repo.fetchProfiles();
});

/// ViewModel managing the currently active viewer profile.
class ActiveProfileViewModel extends AsyncNotifier<Profile?> {
  @override
  Future<Profile?> build() async {
    final authState = ref.watch(authViewModelProvider);
    if (authState.asData?.value != AuthStatus.authenticated) {
      return null;
    }

    final repo = ref.watch(profileRepositoryProvider);
    final savedId = await repo.readSavedProfileId();
    if (savedId == null || savedId.isEmpty) {
      return null;
    }

    try {
      final profiles = await ref.watch(profilesProvider.future);
      for (final profile in profiles) {
        if (profile.id == savedId) {
          return profile;
        }
      }
      return null;
    } on CinematexException {
      return null;
    }
  }

  /// Selects [profile] as active and persists its ID locally.
  Future<void> selectProfile(Profile profile) async {
    final id = profile.id;
    if (id != null && id.isNotEmpty) {
      await ref.read(profileRepositoryProvider).saveActiveProfileId(id);
    }
    state = AsyncData(profile);
  }

  /// Clears the active profile selection (returns to *"Qui regarde ?"*).
  Future<void> clearProfile() async {
    await ref.read(profileRepositoryProvider).clearActiveProfileId();
    state = const AsyncData(null);
  }
}

final activeProfileViewModelProvider =
    AsyncNotifierProvider<ActiveProfileViewModel, Profile?>(
      ActiveProfileViewModel.new,
    );
