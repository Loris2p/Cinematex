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

/// ViewModel managing the locally persisted default startup profile ID.
class DefaultProfileIdViewModel extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final authState = ref.watch(authViewModelProvider);
    if (authState.asData?.value != AuthStatus.authenticated) {
      return null;
    }
    return ref.watch(profileRepositoryProvider).readDefaultProfileId();
  }

  /// Sets or clears (`null`/empty) the default startup profile ID locally.
  Future<void> setDefaultProfileId(String? profileId) async {
    final normalized = (profileId == null || profileId.trim().isEmpty)
        ? null
        : profileId.trim();
    state = AsyncData(normalized);
    await ref.read(profileRepositoryProvider).saveDefaultProfileId(normalized);
  }
}

final defaultProfileIdViewModelProvider =
    AsyncNotifierProvider<DefaultProfileIdViewModel, String?>(
      DefaultProfileIdViewModel.new,
    );

/// ViewModel managing the currently active viewer profile.
///
/// If a local default startup profile ID is configured and still exists in
/// Firestore, it is automatically selected on launch.
class ActiveProfileViewModel extends AsyncNotifier<Profile?> {
  @override
  Future<Profile?> build() async {
    final authState = ref.watch(authViewModelProvider);
    if (authState.asData?.value != AuthStatus.authenticated) {
      return null;
    }

    final repo = ref.read(profileRepositoryProvider);
    final defaultId = await repo.readDefaultProfileId();
    if (defaultId == null || defaultId.trim().isEmpty) {
      return null;
    }

    final List<Profile> profiles;
    try {
      profiles = await repo.fetchProfiles();
    } on Object {
      // Keep defaultProfileId intact on transient network/API errors.
      return null;
    }

    for (final profile in profiles) {
      if (profile.id == defaultId) {
        return profile;
      }
    }

    // Default profile no longer exists in Firestore: clear stale preference.
    await repo.saveDefaultProfileId(null);
    ref.invalidate(defaultProfileIdViewModelProvider);
    return null;
  }

  /// Selects [profile] as active for the current session.
  ///
  /// When [setAsDefault] is `true`, [profile.id] is also persisted as the
  /// device's default startup profile.
  Future<void> selectProfile(
    Profile profile, {
    bool setAsDefault = false,
  }) async {
    final id = profile.id;
    if (id != null && id.isNotEmpty) {
      await ref.read(profileRepositoryProvider).saveActiveProfileId(id);
      if (setAsDefault) {
        await ref
            .read(defaultProfileIdViewModelProvider.notifier)
            .setDefaultProfileId(id);
      }
    }
    state = AsyncData(profile);
  }

  /// Clears the active profile selection (returns to *"Qui regarde ?"*)
  /// without modifying the configured default startup profile.
  Future<void> clearProfile() async {
    await ref.read(profileRepositoryProvider).clearActiveProfileId();
    state = const AsyncData(null);
  }
}

final activeProfileViewModelProvider =
    AsyncNotifierProvider<ActiveProfileViewModel, Profile?>(
      ActiveProfileViewModel.new,
    );
