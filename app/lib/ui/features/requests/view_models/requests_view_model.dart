import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/repositories/request_repository.dart';
import '../../profiles/view_models/profiles_view_model.dart';

/// Lists programme requests submitted by the active profile.
final profileRequestsProvider = FutureProvider<List<MediaRequest>>((ref) async {
  final profileId = ref.watch(activeProfileViewModelProvider).asData?.value?.id;
  if (profileId == null || profileId.isEmpty) {
    return const <MediaRequest>[];
  }
  return ref
      .watch(requestRepositoryProvider)
      .fetchRequestsForProfile(profileId);
});

/// Matches an `available` [MediaRequest] against the active profile's catalog
/// so the user can jump directly to its detail screen.
Media? findMatchingCatalogMedia(MediaRequest request, List<Media> catalog) {
  if (request.tmdbId != null) {
    for (final media in catalog) {
      if (media.tmdbId == request.tmdbId && media.type == request.type) {
        return media;
      }
    }
  }
  final normalizedTitle = request.title.trim().toLowerCase();
  if (normalizedTitle.isEmpty) return null;
  for (final media in catalog) {
    if (media.type == request.type &&
        media.title.trim().toLowerCase() == normalizedTitle) {
      return media;
    }
  }
  return null;
}

/// Immutable state for the TMDB search & request submission form.
final class RequestFormState {
  const RequestFormState({
    this.selectedType = MediaType.movie,
    this.results = const AsyncData<List<TmdbSearchResult>>([]),
    this.submitting = false,
  });

  final MediaType selectedType;
  final AsyncValue<List<TmdbSearchResult>> results;
  final bool submitting;

  RequestFormState copyWith({
    MediaType? selectedType,
    AsyncValue<List<TmdbSearchResult>>? results,
    bool? submitting,
  }) {
    return RequestFormState(
      selectedType: selectedType ?? this.selectedType,
      results: results ?? this.results,
      submitting: submitting ?? this.submitting,
    );
  }
}

/// ViewModel handling TMDB search and programme request creation.
class RequestsViewModel extends Notifier<RequestFormState> {
  @override
  RequestFormState build() => const RequestFormState();

  void setMediaType(MediaType type) {
    state = state.copyWith(
      selectedType: type,
      results: const AsyncData<List<TmdbSearchResult>>([]),
    );
  }

  Future<void> searchTmdb(String query, {required String language}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        results: const AsyncData<List<TmdbSearchResult>>([]),
      );
      return;
    }

    state = state.copyWith(results: const AsyncLoading());
    try {
      final results = await ref
          .read(requestRepositoryProvider)
          .searchTmdb(
            query: trimmed,
            type: state.selectedType,
            language: language,
          );
      state = state.copyWith(results: AsyncData(results));
    } on Object catch (e, st) {
      state = state.copyWith(results: AsyncError(e, st));
    }
  }

  /// Submits a programme request (either from a TMDB pick or manual title).
  Future<MediaRequest?> submitRequest({
    required String title,
    int? tmdbId,
    String? posterUrl,
  }) async {
    final profileId = ref
        .read(activeProfileViewModelProvider)
        .asData
        ?.value
        ?.id;
    if (profileId == null || profileId.isEmpty || title.trim().isEmpty) {
      return null;
    }

    state = state.copyWith(submitting: true);
    try {
      final created = await ref
          .read(requestRepositoryProvider)
          .submitRequest(
            profileId: profileId,
            type: state.selectedType,
            title: title.trim(),
            tmdbId: tmdbId,
            posterUrl: posterUrl,
          );
      ref.invalidate(profileRequestsProvider);
      return created;
    } finally {
      state = state.copyWith(submitting: false);
    }
  }
}

final requestsViewModelProvider =
    NotifierProvider<RequestsViewModel, RequestFormState>(
      RequestsViewModel.new,
    );
