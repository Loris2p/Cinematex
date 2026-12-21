import 'package:cinematex_app/domain/use_cases/home_feed_use_case.dart';
import 'package:cinematex_app/l10n/generated/app_localizations.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_app/ui/features/home/view_models/home_view_model.dart';
import 'package:cinematex_app/ui/features/home/views/home_view.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('HomeView Hero Banner', () {
    final movieA = Media(
      id: 'm1',
      type: MediaType.movie,
      title: 'Inception',
      tmdbId: 27205,
      overview: 'Un voleur infiltre les rêves.',
      posterUrl: '',
      backdropUrl: '',
      allowedProfiles: ['p1'],
      filePath: '/Films/inception.mkv',
    );
    final seriesB = Media(
      id: 's1',
      type: MediaType.series,
      title: 'Severance',
      tmdbId: 95396,
      overview: 'Lumon Industries.',
      posterUrl: '',
      backdropUrl: '',
      allowedProfiles: ['p1'],
    );

    final progressA = Progress(
      profileId: 'p1',
      mediaId: 'm1',
      positionSec: 1800,
      durationSec: 4500, // 45 min left
      completed: false,
      updatedAt: DateTime.utc(2026, 12, 12, 20),
    );

    final detailsA = TmdbMediaDetails(
      tmdbId: 27205,
      type: MediaType.movie,
      releaseYear: 2010,
      voteAverage: 8.4,
      genres: const ['Science-Fiction', 'Thriller'],
      runtimeMinutes: 148,
    );

    final detailsB = TmdbMediaDetails(
      tmdbId: 95396,
      type: MediaType.series,
      releaseYear: 2022,
      voteAverage: 8.5,
      genres: const ['Drame'],
      numberOfSeasons: 2,
    );

    testWidgets(
      'displays TMDB metadata, progress remaining time, and carousel controls',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final feed = HomeFeed(
          featuredItems: [movieA, seriesB],
          continueWatching: [
            ContinueWatchingItem(media: movieA, progress: progressA),
          ],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: {'m1': progressA},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('En cours'), findsOneWidget);
        expect(find.text('Il reste 45 min'), findsOneWidget);
        expect(
          find.text('2010 · ★ 8.4 · 2h 28 · Science-Fiction, Thriller'),
          findsOneWidget,
        );

        // Step carousel to the second featured item (Severance).
        await tester.tap(find.byTooltip('Programme suivant'));
        await tester.pumpAndSettle();

        expect(find.text('2022 · ★ 8.5 · 2 saisons · Drame'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-scrolls featured carousel periodically even when hero has focus',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final feed = HomeFeed(
          featuredItems: [movieA, seriesB],
          continueWatching: const [],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: const {},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('2010 · ★ 8.4 · 2h 28 · Science-Fiction, Thriller'),
          findsOneWidget,
        );

        // Advance past the 6-second auto-scroll interval.
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        expect(find.text('2022 · ★ 8.5 · 2 saisons · Drame'), findsOneWidget);
      },
    );

    testWidgets(
      'updates Hero Banner dynamically when a catalog card receives D-pad focus',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final feed = HomeFeed(
          featuredItems: [movieA],
          continueWatching: const [],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: const {},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially showing Inception in the hero.
        expect(
          find.text('2010 · ★ 8.4 · 2h 28 · Science-Fiction, Thriller'),
          findsOneWidget,
        );

        // Move focus down from hero Play button -> Movies card -> Series card.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(find.text('2022 · ★ 8.5 · 2 saisons · Drame'), findsOneWidget);
      },
    );

    testWidgets(
      'adapts hero height dynamically on compact mobile viewports without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final feed = HomeFeed(
          featuredItems: [movieA, seriesB],
          continueWatching: [
            ContinueWatchingItem(media: movieA, progress: progressA),
          ],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: {'m1': progressA},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('En cours'), findsOneWidget);
        expect(find.text('Il reste 45 min'), findsOneWidget);
        expect(find.byTooltip('Programme suivant'), findsOneWidget);
      },
    );

    testWidgets(
      'shows progressive bottom fade mask while more content exists below',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final feed = HomeFeed(
          featuredItems: [movieA, seriesB],
          continueWatching: [
            ContinueWatchingItem(media: movieA, progress: progressA),
          ],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: {'m1': progressA},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BackdropFilter), findsNothing);

        // At top with content below: single ShaderMask is active.
        expect(find.byType(ShaderMask), findsOneWidget);

        // Partial scroll still leaves content below: fade mask remains visible.
        await tester.drag(find.byType(ListView).first, const Offset(0, -150));
        await tester.pumpAndSettle();
        expect(find.byType(ShaderMask), findsOneWidget);

        // Scroll all the way to the bottom: fade mask disappears completely.
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pumpAndSettle();

        expect(find.byType(ShaderMask), findsNothing);
      },
    );

    testWidgets(
      'scrolls back to top when a hero button gains focus in traditional mode',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );

        final feed = HomeFeed(
          featuredItems: [movieA, seriesB],
          continueWatching: [
            ContinueWatchingItem(media: movieA, progress: progressA),
          ],
          movies: [movieA],
          series: [seriesB],
          progressByMediaId: {'m1': progressA},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeFeedProvider.overrideWith((_) async => feed),
              tmdbMediaDetailsProvider((
                tmdbId: 27205,
                type: MediaType.movie,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsA),
              tmdbMediaDetailsProvider((
                tmdbId: 95396,
                type: MediaType.series,
                language: 'fr-FR',
              )).overrideWith((_) async => detailsB),
            ],
            child: MaterialApp(
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildCinematexTheme(AppThemePreset.blue),
              home: const Scaffold(body: HomeView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );

        // Save the hero button's focus node (autofocus is active initially).
        final heroFocusNode = FocusManager.instance.primaryFocus;
        expect(heroFocusNode, isNotNull);

        // Move focus away from the hero, then scroll down.
        heroFocusNode!.unfocus();
        await tester.pump();
        scrollable.position.jumpTo(280);
        await tester.pumpAndSettle();
        expect(scrollable.position.pixels, greaterThan(0));

        // Move focus back to the hero button via D-pad.
        heroFocusNode.requestFocus();
        await tester.pumpAndSettle();

        expect(scrollable.position.pixels, 0.0);
      },
    );
  });
}
