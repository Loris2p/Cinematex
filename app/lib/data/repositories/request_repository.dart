import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/core_providers.dart';

/// Repository managing programme requests in Firestore and optional TMDB search.
class RequestRepository {
  RequestRepository({
    required this._firestoreClient,
    required this._tmdbSearchClient,
  });

  final FirestoreClient _firestoreClient;
  final TmdbSearchClient _tmdbSearchClient;

  /// Lists requests created by [profileId], newest first.
  Future<List<MediaRequest>> fetchRequestsForProfile(String profileId) {
    return _firestoreClient.listRequests(profileId: profileId);
  }

  /// Creates a new `pending` programme request in Firestore.
  Future<MediaRequest> submitRequest({
    required String profileId,
    required MediaType type,
    required String title,
    int? tmdbId,
    String? posterUrl,
  }) {
    final request = MediaRequest(
      profileId: profileId,
      tmdbId: tmdbId,
      type: type,
      title: title.trim(),
      posterUrl: posterUrl,
      status: RequestStatus.pending,
      createdAt: DateTime.now().toUtc(),
    );
    return _firestoreClient.createRequest(request);
  }

  /// Searches TMDB v3 (`/search/movie` or `/search/tv`).
  Future<List<TmdbSearchResult>> searchTmdb({
    required String query,
    required MediaType type,
    String language = 'fr-FR',
  }) {
    return _tmdbSearchClient.search(
      query: query,
      type: type,
      language: language,
    );
  }
}

final requestRepositoryProvider = Provider<RequestRepository>((ref) {
  return RequestRepository(
    firestoreClient: ref.watch(firestoreClientProvider),
    tmdbSearchClient: ref.watch(tmdbSearchClientProvider),
  );
});
