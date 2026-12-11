import 'package:cinematex_app/data/services/playback_preferences.dart';
import 'package:cinematex_app/ui/features/player/view_models/player_progress_tracker.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlayerProgressTracker', () {
    test('detects completion at >= 92%', () {
      expect(
        PlayerProgressTracker.isCompleted(positionSec: 0, durationSec: 1000),
        isFalse,
      );
      expect(
        PlayerProgressTracker.isCompleted(positionSec: 919, durationSec: 1000),
        isFalse,
      );
      expect(
        PlayerProgressTracker.isCompleted(positionSec: 920, durationSec: 1000),
        isTrue,
      );
      expect(
        PlayerProgressTracker.isCompleted(positionSec: 500, durationSec: 0),
        isFalse,
      );
    });

    test('finds next episode in sorted order', () {
      const ep1 = Episode(
        id: 'e1',
        season: 1,
        episode: 1,
        title: 'S1E1',
        filePath: '/1',
      );
      const ep2 = Episode(
        id: 'e2',
        season: 1,
        episode: 2,
        title: 'S1E2',
        filePath: '/2',
      );
      const ep3 = Episode(
        id: 'e3',
        season: 2,
        episode: 1,
        title: 'S2E1',
        filePath: '/3',
      );

      expect(
        PlayerProgressTracker.findNextEpisode(
          currentEpisode: ep1,
          episodes: const [ep3, ep1, ep2],
        ),
        ep2,
      );
      expect(
        PlayerProgressTracker.findNextEpisode(
          currentEpisode: ep2,
          episodes: const [ep3, ep1, ep2],
        ),
        ep3,
      );
      expect(
        PlayerProgressTracker.findNextEpisode(
          currentEpisode: ep3,
          episodes: const [ep3, ep1, ep2],
        ),
        isNull,
      );
    });

    test('matches ISO language aliases across language and title fields', () {
      expect(
        PlayerProgressTracker.matchesLanguage(
          preferredLang: 'fr',
          trackLanguage: 'fre',
        ),
        isTrue,
      );
      expect(
        PlayerProgressTracker.matchesLanguage(
          preferredLang: 'fr',
          trackLanguage: 'fr-FR',
        ),
        isTrue,
      );
      expect(
        PlayerProgressTracker.matchesLanguage(
          preferredLang: 'fr',
          trackTitle: 'French (VFF)',
        ),
        isTrue,
      );
      expect(
        PlayerProgressTracker.matchesLanguage(
          preferredLang: 'en',
          trackLanguage: 'eng',
        ),
        isTrue,
      );
      expect(
        PlayerProgressTracker.matchesLanguage(
          preferredLang: 'fr',
          trackLanguage: 'eng',
          trackTitle: 'English',
        ),
        isFalse,
      );
    });
  });

  group('HdrDisplayMode', () {
    test('roundtrips storage keys with safe default', () {
      for (final mode in HdrDisplayMode.values) {
        expect(HdrDisplayMode.fromStorageKey(mode.storageKey), mode);
      }
      expect(HdrDisplayMode.fromStorageKey('unknown'), HdrDisplayMode.auto);
    });
  });
}
