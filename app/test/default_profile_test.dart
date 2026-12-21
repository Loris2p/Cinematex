import 'package:cinematex_app/data/repositories/profile_repository.dart';
import 'package:cinematex_app/data/services/app_update_service.dart';
import 'package:cinematex_app/data/services/core_providers.dart';
import 'package:cinematex_app/data/services/playback_preferences.dart';
import 'package:cinematex_app/l10n/generated/app_localizations.dart';
import 'package:cinematex_app/ui/core/theme/app_theme_preset.dart';
import 'package:cinematex_app/ui/core/theme/locale_view_model.dart';
import 'package:cinematex_app/ui/core/theme/theme_view_model.dart';
import 'package:cinematex_app/ui/features/auth/view_models/auth_view_model.dart';
import 'package:cinematex_app/ui/features/profiles/view_models/profiles_view_model.dart';
import 'package:cinematex_app/ui/features/profiles/views/profile_picker_view.dart';
import 'package:cinematex_app/ui/features/settings/views/settings_view.dart';
import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeProfileRepository implements ProfileRepository {
  _FakeProfileRepository({
    this.profiles = const [],
    this.defaultProfileId,
    this.throwOnFetch = false,
  });

  List<Profile> profiles;
  String? activeProfileId;
  String? defaultProfileId;
  bool throwOnFetch;

  @override
  Future<List<Profile>> fetchProfiles() async {
    if (throwOnFetch) {
      throw const NetworkException('offline');
    }
    return profiles;
  }

  @override
  Future<String?> readSavedProfileId() async => activeProfileId;

  @override
  Future<void> saveActiveProfileId(String profileId) async {
    activeProfileId = profileId;
  }

  @override
  Future<void> clearActiveProfileId() async {
    activeProfileId = null;
  }

  @override
  Future<String?> readDefaultProfileId() async => defaultProfileId;

  @override
  Future<void> saveDefaultProfileId(String? profileId) async {
    defaultProfileId = (profileId == null || profileId.trim().isEmpty)
        ? null
        : profileId.trim();
  }
}

class _FakeAuthViewModel extends AuthViewModel {
  _FakeAuthViewModel(this._status);

  final AuthStatus _status;

  @override
  Future<AuthStatus> build() async => _status;
}

class _FakeThemePresetViewModel extends ThemePresetViewModel {
  @override
  Future<AppThemePreset> build() async => AppThemePreset.blue;
}

class _FakeLocaleViewModel extends LocaleViewModel {
  @override
  Future<Locale?> build() async => const Locale('fr');
}

class _FakeHdrModeViewModel extends HdrModeViewModel {
  @override
  Future<HdrDisplayMode> build() async => HdrDisplayMode.auto;
}

class _FakeFtpConfigViewModel extends FtpConfigViewModel {
  @override
  Future<FtpConfig> build() async => const FtpConfig();
}

class _FakeAppUpdateViewModel extends AppUpdateViewModel {
  @override
  Future<AppUpdateCheckResult?> build() async => null;
}

void main() {
  const loris = Profile(id: 'p1', name: 'Loris', avatarUrl: '', isKid: false);
  const leo = Profile(id: 'p2', name: 'Léo', avatarUrl: '', isKid: true);

  ProviderContainer makeContainer(_FakeProfileRepository repo) {
    final container = ProviderContainer(
      overrides: [
        authViewModelProvider.overrideWith(
          () => _FakeAuthViewModel(AuthStatus.authenticated),
        ),
        profileRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('ActiveProfileViewModel & DefaultProfileIdViewModel', () {
    test('returns null when no default profile is configured', () async {
      final repo = _FakeProfileRepository(profiles: const [loris, leo]);
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      final active = await container.read(
        activeProfileViewModelProvider.future,
      );

      expect(active, isNull);
      expect(repo.defaultProfileId, isNull);
    });

    test('auto-selects configured default profile on launch', () async {
      final repo = _FakeProfileRepository(
        profiles: const [loris, leo],
        defaultProfileId: 'p2',
      );
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      final active = await container.read(
        activeProfileViewModelProvider.future,
      );

      expect(active, leo);
      expect(repo.defaultProfileId, 'p2');
    });

    test('clears stale default profile when missing from Firestore', () async {
      final repo = _FakeProfileRepository(
        profiles: const [loris],
        defaultProfileId: 'deleted-id',
      );
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      final active = await container.read(
        activeProfileViewModelProvider.future,
      );

      expect(active, isNull);
      expect(repo.defaultProfileId, isNull);
    });

    test('keeps default profile intact when fetching profiles fails', () async {
      final repo = _FakeProfileRepository(
        profiles: const [loris],
        defaultProfileId: 'p1',
        throwOnFetch: true,
      );
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      final active = await container.read(
        activeProfileViewModelProvider.future,
      );

      expect(active, isNull);
      expect(repo.defaultProfileId, 'p1');
    });

    test('clearProfile resets active profile but keeps default', () async {
      final repo = _FakeProfileRepository(
        profiles: const [loris, leo],
        defaultProfileId: 'p1',
      );
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      final active = await container.read(
        activeProfileViewModelProvider.future,
      );
      expect(active, loris);

      await container
          .read(activeProfileViewModelProvider.notifier)
          .clearProfile();

      expect(
        container.read(activeProfileViewModelProvider).asData?.value,
        isNull,
      );
      expect(repo.activeProfileId, isNull);
      expect(repo.defaultProfileId, 'p1');
    });

    test('selectProfile with setAsDefault persists default profile', () async {
      final repo = _FakeProfileRepository(profiles: const [loris, leo]);
      final container = makeContainer(repo);

      await container.read(authViewModelProvider.future);
      await container.read(defaultProfileIdViewModelProvider.future);
      await container
          .read(activeProfileViewModelProvider.notifier)
          .selectProfile(leo, setAsDefault: true);

      expect(container.read(activeProfileViewModelProvider).asData?.value, leo);
      expect(
        container.read(defaultProfileIdViewModelProvider).asData?.value,
        'p2',
      );
      expect(repo.activeProfileId, 'p2');
      expect(repo.defaultProfileId, 'p2');
    });
  });

  group('Widgets', () {
    testWidgets('ProfilePickerView shows default badge and saves selection', (
      tester,
    ) async {
      final repo = _FakeProfileRepository(
        profiles: const [loris, leo],
        defaultProfileId: 'p1',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authViewModelProvider.overrideWith(
              () => _FakeAuthViewModel(AuthStatus.authenticated),
            ),
            profileRepositoryProvider.overrideWithValue(repo),
            appVersionProvider.overrideWith((_) async => 'v1.2.0+5'),
          ],
          child: const MaterialApp(
            locale: Locale('fr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePickerView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Par défaut'), findsOneWidget);
      expect(find.text('Définir comme profil par défaut'), findsOneWidget);

      await tester.tap(find.text('Définir comme profil par défaut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Léo'));
      await tester.pumpAndSettle();

      expect(repo.activeProfileId, 'p2');
      expect(repo.defaultProfileId, 'p2');
    });

    testWidgets('SettingsView updates default startup profile chips', (
      tester,
    ) async {
      final repo = _FakeProfileRepository(
        profiles: const [loris, leo],
        defaultProfileId: 'p1',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authViewModelProvider.overrideWith(
              () => _FakeAuthViewModel(AuthStatus.authenticated),
            ),
            profileRepositoryProvider.overrideWithValue(repo),
            themePresetViewModelProvider.overrideWith(
              _FakeThemePresetViewModel.new,
            ),
            localeViewModelProvider.overrideWith(_FakeLocaleViewModel.new),
            hdrModeViewModelProvider.overrideWith(_FakeHdrModeViewModel.new),
            ftpConfigViewModelProvider.overrideWith(
              _FakeFtpConfigViewModel.new,
            ),
            appUpdateViewModelProvider.overrideWith(
              _FakeAppUpdateViewModel.new,
            ),
            appVersionProvider.overrideWith((_) async => 'v1.2.0+5'),
          ],
          child: const MaterialApp(
            locale: Locale('fr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SettingsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Profil par défaut au démarrage'), findsOneWidget);
      expect(find.text('Demander à chaque fois'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Léo'));
      await tester.pumpAndSettle();
      expect(repo.defaultProfileId, 'p2');

      await tester.tap(
        find.widgetWithText(ChoiceChip, 'Demander à chaque fois'),
      );
      await tester.pumpAndSettle();
      expect(repo.defaultProfileId, isNull);
    });
  });
}
