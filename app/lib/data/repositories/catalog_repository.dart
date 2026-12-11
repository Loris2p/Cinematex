import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/core_providers.dart';

/// Repository exposing read-only media catalog and series episodes from Firestore.
class CatalogRepository {
  CatalogRepository({required this._firestoreClient});

  final FirestoreClient _firestoreClient;

  /// Lists media items visible to [profileId].
  Future<List<Media>> fetchCatalogForProfile(String profileId) {
    return _firestoreClient.listMedia(allowedForProfileId: profileId);
  }

  /// Fetches a single media item by [mediaId], or `null` if not found.
  Future<Media?> fetchMediaById(String mediaId) {
    return _firestoreClient.getMedia(mediaId);
  }

  /// Lists all episodes of a series sorted by `(season, episode)`.
  Future<List<Episode>> fetchEpisodes(String mediaId) {
    return _firestoreClient.listEpisodes(mediaId);
  }
}

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return CatalogRepository(firestoreClient: ref.watch(firestoreClientProvider));
});
