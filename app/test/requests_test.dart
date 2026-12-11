import 'package:cinematex_app/domain/use_cases/home_feed_use_case.dart';
import 'package:cinematex_app/l10n/generated/app_localizations.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_app/ui/features/home/view_models/home_view_model.dart';
import 'package:cinematex_app/ui/features/requests/view_models/requests_view_model.dart';
import 'package:cinematex_app/ui/features/requests/views/requests_view.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('findMatchingCatalogMedia', () {
    final catalog = [
      Media(
        id: 'm1',
        type: MediaType.movie,
        title: 'Inception',
        tmdbId: 27205,
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
        filePath: '/a.mkv',
      ),
      Media(
        id: 's1',
        type: MediaType.series,
        title: 'Severance',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
      ),
    ];

    test('matches by tmdbId first, then by case-insensitive title', () {
      const byTmdb = MediaRequest(
        id: 'r1',
        profileId: 'p1',
        tmdbId: 27205,
        type: MediaType.movie,
        title: 'Inception (FR)',
        status: RequestStatus.available,
      );
      expect(findMatchingCatalogMedia(byTmdb, catalog)?.id, 'm1');

      const byTitle = MediaRequest(
        id: 'r2',
        profileId: 'p1',
        type: MediaType.series,
        title: '  severance ',
        status: RequestStatus.available,
      );
      expect(findMatchingCatalogMedia(byTitle, catalog)?.id, 's1');

      const missing = MediaRequest(
        id: 'r3',
        profileId: 'p1',
        type: MediaType.movie,
        title: 'Unknown',
        status: RequestStatus.available,
      );
      expect(findMatchingCatalogMedia(missing, catalog), isNull);
    });
  });

  group('RequestsView widget tests', () {
    testWidgets('renders request statuses, progress percent and open button', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final availableMovie = Media(
        id: 'm1',
        type: MediaType.movie,
        title: 'Dune',
        tmdbId: 438631,
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
        filePath: '/dune.mkv',
      );
      final feed = HomeFeed(
        featured: availableMovie,
        continueWatching: const [],
        movies: [availableMovie],
        series: const [],
        progressByMediaId: const {},
      );
      const requests = [
        MediaRequest(
          id: 'r1',
          profileId: 'p1',
          type: MediaType.movie,
          title: 'Interstellar',
          status: RequestStatus.inProgress,
          progressPercent: 60,
        ),
        MediaRequest(
          id: 'r2',
          profileId: 'p1',
          tmdbId: 438631,
          type: MediaType.movie,
          title: 'Dune',
          status: RequestStatus.available,
        ),
        MediaRequest(
          id: 'r3',
          profileId: 'p1',
          type: MediaType.series,
          title: 'Dark',
          status: RequestStatus.pending,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeFeedProvider.overrideWith((_) async => feed),
            profileRequestsProvider.overrideWith((_) async => requests),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildCinematexTheme(AppThemePreset.netflix),
            home: const Scaffold(body: RequestsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demander un programme'), findsOneWidget);
      expect(find.text('Interstellar'), findsOneWidget);
      expect(find.text('En préparation'), findsOneWidget);
      expect(find.text('60 %'), findsOneWidget);
      expect(find.text('Dune'), findsOneWidget);
      expect(find.text('Disponible'), findsOneWidget);
      expect(find.text('Voir la fiche'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('En attente'), findsOneWidget);
    });
  });
}
