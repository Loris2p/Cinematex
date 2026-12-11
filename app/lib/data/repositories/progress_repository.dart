import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/core_providers.dart';

/// Repository reading and saving playback progress entries in Firestore.
class ProgressRepository {
  ProgressRepository({required this._firestoreClient});

  final FirestoreClient _firestoreClient;

  /// Lists all progress entries for [profileId] sorted by `updatedAt` desc.
  Future<List<Progress>> fetchProgressForProfile(String profileId) {
    return _firestoreClient.listProgress(profileId: profileId);
  }

  /// Fetches a single progress entry for a movie or episode.
  Future<Progress?> fetchProgress({
    required String profileId,
    required String mediaId,
    String? episodeId,
  }) {
    return _firestoreClient.getProgress(
      profileId: profileId,
      mediaId: mediaId,
      episodeId: episodeId,
    );
  }

  /// Upserts a playback progress document in Firestore.
  Future<Progress> saveProgress(Progress progress) {
    return _firestoreClient.saveProgress(progress);
  }
}

final progressRepositoryProvider = Provider<ProgressRepository>((ref) {
  return ProgressRepository(
    firestoreClient: ref.watch(firestoreClientProvider),
  );
});
