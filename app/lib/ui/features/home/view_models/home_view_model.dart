import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/use_cases/home_feed_use_case.dart';
import '../../profiles/view_models/profiles_view_model.dart';

/// Loads the [HomeFeed] (catalog + continue watching) for the active profile.
final homeFeedProvider = FutureProvider<HomeFeed>((ref) async {
  final activeProfile = ref.watch(activeProfileViewModelProvider).asData?.value;
  final profileId = activeProfile?.id;
  if (profileId == null || profileId.isEmpty) {
    return HomeFeed(
      continueWatching: const [],
      movies: const [],
      series: const [],
      progressByMediaId: const {},
    );
  }
  final useCase = ref.watch(homeFeedUseCaseProvider);
  return useCase.execute(profileId);
});

/// ViewModel holding the instant local search query on the Home screen.
class HomeSearchQueryViewModel extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) {
    state = value;
  }

  void clear() {
    state = '';
  }
}

final homeSearchQueryProvider =
    NotifierProvider<HomeSearchQueryViewModel, String>(
      HomeSearchQueryViewModel.new,
    );

/// Monotonic signal incremented when the user taps Home while already on Home
/// to scroll the catalog back to the top.
class HomeScrollToTopSignal extends Notifier<int> {
  @override
  int build() => 0;

  void trigger() {
    state = state + 1;
  }
}

final homeScrollToTopSignalProvider =
    NotifierProvider<HomeScrollToTopSignal, int>(HomeScrollToTopSignal.new);
