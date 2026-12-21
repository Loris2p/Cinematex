import 'dart:async';

import 'package:cinematex_app/app.dart';
import 'package:cinematex_app/data/services/core_providers.dart';
import 'package:cinematex_app/domain/use_cases/home_feed_use_case.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_app/ui/core/theme/locale_view_model.dart';
import 'package:cinematex_app/ui/core/theme/theme_view_model.dart';
import 'package:cinematex_app/ui/core/widgets/adaptive_scaffold.dart';
import 'package:cinematex_app/ui/features/auth/view_models/auth_view_model.dart';
import 'package:cinematex_app/ui/features/home/view_models/home_view_model.dart';
import 'package:cinematex_app/ui/features/profiles/view_models/profiles_view_model.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAuthViewModel extends AuthViewModel {
  _FakeAuthViewModel(this._initialStatus);

  final AuthStatus _initialStatus;

  @override
  Future<AuthStatus> build() async => _initialStatus;

  @override
  Future<void> signIn({required String email, required String password}) async {
    state = const AsyncData(AuthStatus.authenticated);
  }

  @override
  Future<void> signOut() async {
    state = const AsyncData(AuthStatus.unauthenticated);
  }
}

class _FakeActiveProfileViewModel extends ActiveProfileViewModel {
  _FakeActiveProfileViewModel([this._initialProfile]);

  final Profile? _initialProfile;

  @override
  Future<Profile?> build() async => _initialProfile;

  @override
  Future<void> selectProfile(
    Profile profile, {
    bool setAsDefault = false,
  }) async {
    state = AsyncData(profile);
  }

  @override
  Future<void> clearProfile() async {
    state = const AsyncData(null);
  }
}

class _FakeDefaultProfileIdViewModel extends DefaultProfileIdViewModel {
  @override
  Future<String?> build() async => null;

  @override
  Future<void> setDefaultProfileId(String? profileId) async {
    state = AsyncData(profileId);
  }
}

class _FakeThemePresetViewModel extends ThemePresetViewModel {
  @override
  Future<AppThemePreset> build() async => AppThemePreset.blue;

  @override
  Future<void> setPreset(AppThemePreset preset) async {
    state = AsyncData(preset);
  }
}

class _FakeLocaleViewModel extends LocaleViewModel {
  @override
  Future<Locale?> build() async => null;

  @override
  Future<void> setLocale(Locale? locale) async {
    state = AsyncData(locale);
  }
}

void main() {
  testWidgets('unauthenticated user sees LoginView in French and English', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authViewModelProvider.overrideWith(
            () => _FakeAuthViewModel(AuthStatus.unauthenticated),
          ),
          activeProfileViewModelProvider.overrideWith(
            _FakeActiveProfileViewModel.new,
          ),
          defaultProfileIdViewModelProvider.overrideWith(
            _FakeDefaultProfileIdViewModel.new,
          ),
          themePresetViewModelProvider.overrideWith(
            _FakeThemePresetViewModel.new,
          ),
          localeViewModelProvider.overrideWith(_FakeLocaleViewModel.new),
        ],
        child: const CinematexApp(locale: Locale('fr')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connexion Famille'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authViewModelProvider.overrideWith(
            () => _FakeAuthViewModel(AuthStatus.unauthenticated),
          ),
          activeProfileViewModelProvider.overrideWith(
            _FakeActiveProfileViewModel.new,
          ),
          defaultProfileIdViewModelProvider.overrideWith(
            _FakeDefaultProfileIdViewModel.new,
          ),
          themePresetViewModelProvider.overrideWith(
            _FakeThemePresetViewModel.new,
          ),
          localeViewModelProvider.overrideWith(_FakeLocaleViewModel.new),
        ],
        child: const CinematexApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Family Sign In'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('authenticated user picks a profile and views Home catalog', (
    tester,
  ) async {
    const sampleProfiles = [
      Profile(id: 'p1', name: 'Loris', avatarUrl: '', isKid: false),
      Profile(id: 'p2', name: 'Léo', avatarUrl: '', isKid: true),
    ];
    final sampleMovie = Media(
      id: 'm1',
      type: MediaType.movie,
      title: 'Inception',
      overview: 'Dream heist',
      posterUrl: '',
      backdropUrl: '',
      allowedProfiles: ['p1'],
      filePath: '/Disque dur/Films/Inception.mkv',
    );
    final sampleFeed = HomeFeed(
      featured: sampleMovie,
      continueWatching: const [],
      movies: [sampleMovie],
      series: const [],
      progressByMediaId: const {},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authViewModelProvider.overrideWith(
            () => _FakeAuthViewModel(AuthStatus.authenticated),
          ),
          profilesProvider.overrideWith((_) async => sampleProfiles),
          activeProfileViewModelProvider.overrideWith(
            _FakeActiveProfileViewModel.new,
          ),
          defaultProfileIdViewModelProvider.overrideWith(
            _FakeDefaultProfileIdViewModel.new,
          ),
          themePresetViewModelProvider.overrideWith(
            _FakeThemePresetViewModel.new,
          ),
          localeViewModelProvider.overrideWith(_FakeLocaleViewModel.new),
          homeFeedProvider.overrideWith((_) async => sampleFeed),
          appVersionProvider.overrideWith((_) async => 'v1.1.0+3'),
        ],
        child: const CinematexApp(locale: Locale('fr')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Qui regarde ?'), findsOneWidget);
    expect(find.text('Loris'), findsOneWidget);
    expect(find.text('Léo'), findsOneWidget);
    expect(find.text('Enfant'), findsOneWidget);
    expect(find.text('v1.1.0+3'), findsOneWidget);

    await tester.tap(find.text('Loris'));
    await tester.pumpAndSettle();

    expect(find.text('Films'), findsWidgets);
    expect(find.text('Séries'), findsWidgets);
    expect(find.text('Inception'), findsWidgets);
  });

  testWidgets(
    'AdaptiveScaffold switches between NavigationBar and NavigationRail',
    (tester) async {
      const destinations = [
        AdaptiveDestination(
          label: 'Accueil',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
        ),
        AdaptiveDestination(
          label: 'Paramètres',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(480, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: AdaptiveScaffold(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: destinations,
            body: const SizedBox.shrink(),
          ),
        ),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byKey(AdaptiveScaffold.railKey), findsNothing);

      await tester.binding.setSurfaceSize(const Size(1024, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: AdaptiveScaffold(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: destinations,
            body: const SizedBox.shrink(),
          ),
        ),
      );
      expect(find.byKey(AdaptiveScaffold.railKey), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'AdaptiveScaffold expands NavigationRail dynamically on D-pad focus',
    (tester) async {
      const destinations = [
        AdaptiveDestination(
          label: 'Accueil',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
        ),
        AdaptiveDestination(
          label: 'Paramètres',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(960, 540));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildCinematexTheme(AppThemePreset.blue),
          home: AdaptiveScaffold(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: destinations,
            body: Center(
              child: FilledButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('Play'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      double railWidth() =>
          tester.getSize(find.byKey(AdaptiveScaffold.railKey)).width;

      expect(railWidth(), AdaptiveScaffold.collapsedRailWidth);
      final initialIconDx = tester.getCenter(find.byIcon(Icons.home)).dx;

      // Focus moves from body to rail via left D-pad arrow.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getCenter(find.byIcon(Icons.home)).dx,
        closeTo(initialIconDx, 0.01),
      );

      await tester.pumpAndSettle();
      expect(railWidth(), AdaptiveScaffold.extendedRailWidth);
      expect(
        tester.getCenter(find.byIcon(Icons.home)).dx,
        closeTo(initialIconDx, 0.01),
      );

      // Focus returns to body via right D-pad arrow.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(railWidth(), AdaptiveScaffold.collapsedRailWidth);
      expect(
        tester.getCenter(find.byIcon(Icons.home)).dx,
        closeTo(initialIconDx, 0.01),
      );

      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'AdaptiveScaffold orders rail footer as Reload -> Settings -> Profile',
    (tester) async {
      var selectedIndex = 0;
      var reloadCount = 0;

      await tester.binding.setSurfaceSize(const Size(960, 540));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildCinematexTheme(AppThemePreset.blue),
          home: AdaptiveScaffold(
            selectedIndex: selectedIndex,
            onDestinationSelected: (i) => selectedIndex = i,
            footerLeadingActions: [
              AdaptiveRailFooterAction(
                label: 'Actualiser',
                icon: Icons.refresh_rounded,
                onTap: () => reloadCount++,
              ),
            ],
            footerTrailingActions: [
              AdaptiveRailFooterAction(
                label: 'Loris',
                icon: Icons.person_rounded,
                onTap: () {},
              ),
            ],
            destinations: const [
              AdaptiveDestination(
                label: 'Accueil',
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
              ),
              AdaptiveDestination(
                label: 'Paramètres',
                icon: Icons.settings_outlined,
                selectedIcon: Icons.settings_rounded,
                isFooter: true,
              ),
            ],
            body: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reloadY = tester.getCenter(find.byIcon(Icons.refresh_rounded)).dy;
      final settingsY = tester
          .getCenter(find.byIcon(Icons.settings_outlined))
          .dy;
      final profileY = tester.getCenter(find.byIcon(Icons.person_rounded)).dy;

      expect(reloadY, lessThan(settingsY));
      expect(settingsY, lessThan(profileY));

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      expect(reloadCount, 1);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      expect(selectedIndex, 1);

      await tester.binding.setSurfaceSize(null);
    },
  );

  test('all accent presets share the Android TV layout with distinct accent colors', () {
    final accentColors = <Color>{};
    for (final preset in AppThemePreset.values) {
      final tokens = buildCinematexTheme(preset)
          .extension<CinematexThemeTokens>()!;
      expect(tokens.cardLayout, CatalogCardLayout.mixedContinueLandscape);
      expect(tokens.useLandscapeCards(isContinueWatching: true), isTrue);
      expect(tokens.useLandscapeCards(isContinueWatching: false), isFalse);
      expect(tokens.cardRadius, 14);
      expect(tokens.heroHeight, 250);
      expect(tokens.focusColor, preset.accentColor);
      expect(tokens.progressFillColor, preset.accentColor);
      accentColors.add(tokens.focusColor);
    }
    expect(accentColors.length, AppThemePreset.values.length);
  });

  testWidgets('splash screen displays the formatted app version', (
    tester,
  ) async {
    final pendingAuth = Completer<AuthStatus>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authViewModelProvider.overrideWith(
            () => _PendingAuthViewModel(pendingAuth),
          ),
          activeProfileViewModelProvider.overrideWith(
            _FakeActiveProfileViewModel.new,
          ),
          defaultProfileIdViewModelProvider.overrideWith(
            _FakeDefaultProfileIdViewModel.new,
          ),
          themePresetViewModelProvider.overrideWith(
            _FakeThemePresetViewModel.new,
          ),
          localeViewModelProvider.overrideWith(_FakeLocaleViewModel.new),
          appVersionProvider.overrideWith((_) async => 'v1.1.0+3'),
        ],
        child: const CinematexApp(locale: Locale('fr')),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Cinematex'), findsOneWidget);
    expect(find.text('v1.1.0+3'), findsOneWidget);
  });
}

class _PendingAuthViewModel extends AuthViewModel {
  _PendingAuthViewModel(this._completer);

  final Completer<AuthStatus> _completer;

  @override
  Future<AuthStatus> build() => _completer.future;
}
