import 'package:cinematex_app/l10n/generated/app_localizations.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_app/ui/features/media_detail/view_models/media_detail_view_model.dart';
import 'package:cinematex_app/ui/features/media_detail/views/media_detail_view.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('MediaDetailViewModel helpers', () {
    test('formatPlaybackTime formats MM:SS and H:MM:SS', () {
      expect(formatPlaybackTime(0), '00:00');
      expect(formatPlaybackTime(65), '01:05');
      expect(formatPlaybackTime(600), '10:00');
      expect(formatPlaybackTime(3661), '1:01:01');
    });

    test('primaryEpisode prefers recent in-progress, then next unwatched', () {
      final series = Media(
        id: 's1',
        type: MediaType.series,
        title: 'Severance',
        overview: 'Lumon',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
      );
      const ep1 = Episode(
        id: 'ep1',
        season: 1,
        episode: 1,
        title: 'Good News About Hell',
        filePath: '/a.mkv',
      );
      const ep2 = Episode(
        id: 'ep2',
        season: 1,
        episode: 2,
        title: 'Half Loop',
        filePath: '/b.mkv',
      );

      final nextUnwatchedState = MediaDetailState(
        media: series,
        episodes: const [ep1, ep2],
        progressByEpisodeId: {
          'ep1': Progress(
            profileId: 'p1',
            mediaId: 's1',
            episodeId: 'ep1',
            positionSec: 3000,
            durationSec: 3100,
            completed: true,
            updatedAt: DateTime.utc(2026, 12, 11, 18, 0),
          ),
        },
      );
      expect(nextUnwatchedState.primaryEpisode?.id, 'ep2');

      final inProgressState = MediaDetailState(
        media: series,
        episodes: const [ep1, ep2],
        progressByEpisodeId: {
          'ep1': Progress(
            profileId: 'p1',
            mediaId: 's1',
            episodeId: 'ep1',
            positionSec: 420,
            durationSec: 3100,
            completed: false,
            updatedAt: DateTime.utc(2026, 12, 11, 20, 0),
          ),
        },
      );
      expect(inProgressState.primaryEpisode?.id, 'ep1');
    });
  });

  group('MediaDetailView widget tests', () {
    testWidgets('renders movie with resume button and restart button', (
      tester,
    ) async {
      final movie = Media(
        id: 'm1',
        type: MediaType.movie,
        title: 'Inception',
        overview: 'Dream heist',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
        filePath: '/Disque dur/Films/Inception.mkv',
      );
      final detail = MediaDetailState(
        media: movie,
        episodes: const [],
        movieProgress: Progress(
          profileId: 'p1',
          mediaId: 'm1',
          positionSec: 600,
          durationSec: 7200,
          completed: false,
          updatedAt: DateTime.utc(2026, 12, 11, 19, 0),
        ),
        progressByEpisodeId: const {},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaDetailProvider('m1').overrideWith((_) async => detail),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildCinematexTheme(AppThemePreset.blue),
            home: const MediaDetailView(mediaId: 'm1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Inception'), findsOneWidget);
      expect(find.text('Dream heist'), findsOneWidget);
      expect(find.text('Reprendre à 10:00'), findsOneWidget);
      expect(find.text('Recommencer'), findsOneWidget);
    });

    testWidgets('renders series with season selector and watched badge', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final series = Media(
        id: 's1',
        type: MediaType.series,
        title: 'Severance',
        overview: 'Lumon',
        posterUrl: '',
        backdropUrl: '',
        allowedProfiles: ['p1'],
      );
      final detail = MediaDetailState(
        media: series,
        episodes: const [
          Episode(
            id: 'ep1',
            season: 1,
            episode: 1,
            title: 'Pilot',
            filePath: '/s1e1.mkv',
          ),
          Episode(
            id: 'ep2',
            season: 2,
            episode: 1,
            title: 'Season 2 Premiere',
            filePath: '/s2e1.mkv',
          ),
        ],
        progressByEpisodeId: {
          'ep1': Progress(
            profileId: 'p1',
            mediaId: 's1',
            episodeId: 'ep1',
            positionSec: 3000,
            durationSec: 3100,
            completed: true,
            updatedAt: DateTime.utc(2026, 12, 11, 18, 0),
          ),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaDetailProvider('s1').overrideWith((_) async => detail),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildCinematexTheme(AppThemePreset.blue),
            home: const MediaDetailView(mediaId: 's1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Saison 1'), findsOneWidget);
      expect(find.text('Saison 2'), findsOneWidget);
      // Primary episode is S02E01 (next unwatched), so Season 2 is selected initially
      expect(find.text('Season 2 Premiere'), findsOneWidget);

      await tester.tap(find.text('Saison 1'));
      await tester.pumpAndSettle();

      expect(find.text('Pilot'), findsOneWidget);
      expect(find.text('Vu'), findsOneWidget);
    });

    testWidgets(
      'scrolls back to top when header action gains focus in traditional mode',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );

        final series = Media(
          id: 's1',
          type: MediaType.series,
          title: 'Severance',
          overview: 'Lumon Industries.',
          posterUrl: '',
          backdropUrl: '',
          allowedProfiles: ['p1'],
        );
        final episodes = List.generate(
          15,
          (i) => Episode(
            id: 'ep${i + 1}',
            season: 1,
            episode: i + 1,
            title: 'Episode ${i + 1}',
            filePath: '/s1e${i + 1}.mkv',
          ),
        );
        final detail = MediaDetailState(
          media: series,
          episodes: episodes,
          progressByEpisodeId: const {},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaDetailProvider('s1').overrideWith((_) async => detail),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const MediaDetailView(mediaId: 's1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        expect(scrollable.position.maxScrollExtent, greaterThan(0));

        // Save the primary action button's focus node (autofocus is active).
        final primaryFocusNode = FocusManager.instance.primaryFocus;
        expect(primaryFocusNode, isNotNull);

        // Scroll down so the header is partially off-screen.
        primaryFocusNode!.unfocus();
        await tester.pump();
        scrollable.position.jumpTo(320);
        await tester.pumpAndSettle();
        expect(scrollable.position.pixels, greaterThan(0));

        // Move focus back onto the primary action button.
        primaryFocusNode.requestFocus();
        await tester.pumpAndSettle();

        expect(scrollable.position.pixels, 0.0);
      },
    );
  });
}
