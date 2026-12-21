import 'package:cinematex_app/data/repositories/catalog_repository.dart';
import 'package:cinematex_app/data/repositories/progress_repository.dart';
import 'package:cinematex_app/domain/use_cases/home_feed_use_case.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

HomeFeedUseCase _makeUseCase() {
  final httpClient = MockClient((_) async => http.Response('{}', 200));
  final auth = FirebaseAuthClient(
    webApiKey: 'key',
    tokenStorage: MemoryTokenStorage(),
    httpClient: httpClient,
  );
  final firestore = FirestoreClient(
    projectId: 'proj',
    authClient: auth,
    httpClient: httpClient,
  );
  return HomeFeedUseCase(
    catalogRepository: CatalogRepository(firestoreClient: firestore),
    progressRepository: ProgressRepository(firestoreClient: firestore),
  );
}

void main() {
  group('HomeFeedUseCase', () {
    test(
      'builds continue watching sorted desc, deduplicated, and splits catalog',
      () {
        final useCase = _makeUseCase();

        final movie1 = Media(
          id: 'm1',
          type: MediaType.movie,
          title: 'Inception',
          overview: 'Dream heist',
          posterUrl: '',
          backdropUrl: 'https://img/inception_bg.jpg',
          allowedProfiles: ['p1'],
          filePath: '/Disque dur/Films/Inception.mkv',
        );
        final movie2 = Media(
          id: 'm2',
          type: MediaType.movie,
          title: 'Arrival',
          overview: 'Linguistics',
          posterUrl: '',
          backdropUrl: '',
          allowedProfiles: ['p1'],
          filePath: '/Disque dur/Films/Arrival.mkv',
        );
        final series1 = Media(
          id: 's1',
          type: MediaType.series,
          title: 'Severance',
          overview: 'Lumon Industries',
          posterUrl: '',
          backdropUrl: 'https://img/sev_bg.jpg',
          allowedProfiles: ['p1'],
        );

        final progress = [
          Progress(
            id: 'p1_m1',
            profileId: 'p1',
            mediaId: 'm1',
            positionSec: 1200,
            durationSec: 7200,
            completed: false,
            updatedAt: DateTime.utc(2026, 12, 10, 20, 0),
          ),
          Progress(
            id: 'p1_s1_ep1',
            profileId: 'p1',
            mediaId: 's1',
            episodeId: 'ep1',
            positionSec: 300,
            durationSec: 3000,
            completed: false,
            updatedAt: DateTime.utc(2026, 12, 11, 18, 0),
          ),
          Progress(
            id: 'p1_s1_ep2',
            profileId: 'p1',
            mediaId: 's1',
            episodeId: 'ep2',
            positionSec: 600,
            durationSec: 3000,
            completed: false,
            updatedAt: DateTime.utc(2026, 12, 11, 21, 0),
          ),
          Progress(
            id: 'p1_m2',
            profileId: 'p1',
            mediaId: 'm2',
            positionSec: 5000,
            durationSec: 5100,
            completed: true,
            updatedAt: DateTime.utc(2026, 12, 11, 22, 0),
          ),
        ];

        final feed = useCase.buildFeed(
          catalog: [movie1, movie2, series1],
          progressEntries: progress,
        );

        // Continue watching excludes completed movie2 and deduplicates series1
        expect(feed.continueWatching.map((c) => c.media.id), ['s1', 'm1']);
        expect(feed.continueWatching.first.progress.episodeId, 'ep2');

        // Featured picks first continueWatching with backdrop
        expect(feed.featured?.id, 's1');

        // Movies sorted alphabetically
        expect(feed.movies.map((m) => m.title), ['Arrival', 'Inception']);
        expect(feed.series.map((s) => s.title), ['Severance']);

        // Search filters by title or overview
        expect(feed.search('lumon').map((m) => m.id), ['s1']);
        expect(feed.search('INCEP').map((m) => m.id), ['m1']);
        expect(feed.search('unknown'), isEmpty);
      },
    );

    test(
      'featuredItems prioritizes continueWatching, deduplicates and caps at 5',
      () {
        final useCase = _makeUseCase();
        final catalog = [
          for (var i = 1; i <= 7; i++)
            Media(
              id: 'm$i',
              type: MediaType.movie,
              title: 'Movie $i',
              overview: 'Overview $i',
              posterUrl: '',
              backdropUrl: 'https://img/bg$i.jpg',
              allowedProfiles: ['p1'],
            ),
        ];
        final progress = [
          Progress(
            profileId: 'p1',
            mediaId: 'm6',
            positionSec: 300,
            durationSec: 3600,
            completed: false,
            updatedAt: DateTime.utc(2026, 12, 12),
          ),
        ];

        final feed = useCase.buildFeed(
          catalog: catalog,
          progressEntries: progress,
        );

        expect(feed.featuredItems, hasLength(5));
        expect(feed.featuredItems.first.id, 'm6');
        expect(feed.featured?.id, 'm6');
        expect(feed.featuredItems.map((m) => m.id).toSet(), hasLength(5));
      },
    );
  });

  group('AppThemePreset', () {
    test(
      'builds valid ThemeData with CinematexThemeTokens for all accent colors',
      () {
        for (final preset in AppThemePreset.values) {
          final theme = buildCinematexTheme(preset);
          final tokens = theme.extension<CinematexThemeTokens>();
          expect(tokens, isNotNull);
          expect(tokens!.preset, preset);
          expect(tokens.focusColor, preset.accentColor);
          expect(tokens.progressFillColor, preset.accentColor);
          expect(AppThemePreset.fromStorageKey(preset.storageKey), preset);
        }
        expect(AppThemePreset.fromStorageKey('googleTv'), AppThemePreset.blue);
        expect(AppThemePreset.fromStorageKey('netflix'), AppThemePreset.red);
        expect(AppThemePreset.fromStorageKey('plex'), AppThemePreset.amber);
        expect(AppThemePreset.fromStorageKey('mubi'), AppThemePreset.mint);
        expect(AppThemePreset.fromStorageKey('infuse'), AppThemePreset.white);
        expect(
          AppThemePreset.fromStorageKey('nonexistent'),
          AppThemePreset.blue,
        );
      },
    );
  });
}
