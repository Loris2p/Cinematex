import 'package:cinematex_app/data/services/app_update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('compareAppVersion', () {
    test('compares major, minor and patch segments', () {
      expect(compareAppVersion('1.1.1', '1.2.0'), lessThan(0));
      expect(compareAppVersion('1.2.0', '1.1.9'), greaterThan(0));
      expect(compareAppVersion('v1.2.3', '1.2.3'), 0);
      expect(compareAppVersion('2.0', '1.9.9'), greaterThan(0));
    });

    test('compares build numbers when target specifies +build', () {
      expect(compareAppVersion('1.1.1+4', '1.1.1+5'), lessThan(0));
      expect(compareAppVersion('1.1.1+5', '1.1.1+5'), 0);
      expect(compareAppVersion('1.1.1+6', '1.1.1+5'), greaterThan(0));
      expect(compareAppVersion('1.1.1', '1.1.1+1'), lessThan(0));
    });

    test(
      'treats matching major.minor.patch as equal when target omits +build',
      () {
        expect(compareAppVersion('1.1.1+4', '1.1.1'), 0);
        expect(compareAppVersion('v1.1.1+4', 'v1.1.1'), 0);
      },
    );
  });

  group('evaluateAppUpdate', () {
    test(
      'returns upToDate when installed version matches or exceeds latest',
      () {
        final result = evaluateAppUpdate(
          currentVersion: '1.2.0+5',
          remote: const AppReleaseConfig(latestVersion: '1.2.0+5'),
        );
        expect(result.severity, AppUpdateSeverity.upToDate);
        expect(result.hasUpdate, isFalse);
        expect(result.shouldPrompt, isFalse);
      },
    );

    test('returns optional update and respects dismissedVersion', () {
      const remote = AppReleaseConfig(
        latestVersion: '1.2.0+6',
        notes: 'Améliorations TV',
      );

      final fresh = evaluateAppUpdate(
        currentVersion: '1.1.1+4',
        remote: remote,
      );
      expect(fresh.severity, AppUpdateSeverity.optional);
      expect(fresh.isDismissed, isFalse);
      expect(fresh.shouldPrompt, isTrue);

      final dismissed = evaluateAppUpdate(
        currentVersion: '1.1.1+4',
        remote: remote,
        dismissedVersion: '1.2.0+6',
      );
      expect(dismissed.severity, AppUpdateSeverity.optional);
      expect(dismissed.isDismissed, isTrue);
      expect(dismissed.shouldPrompt, isFalse);

      final newerAvailable = evaluateAppUpdate(
        currentVersion: '1.1.1+4',
        remote: const AppReleaseConfig(latestVersion: '1.3.0+7'),
        dismissedVersion: '1.2.0+6',
      );
      expect(newerAvailable.isDismissed, isFalse);
      expect(newerAvailable.shouldPrompt, isTrue);
    });

    test(
      'returns required update when below minVersion regardless of dismiss',
      () {
        final result = evaluateAppUpdate(
          currentVersion: '1.1.1+4',
          remote: const AppReleaseConfig(
            latestVersion: '1.3.0+8',
            minVersion: '1.2.0+1',
          ),
          dismissedVersion: '1.3.0+8',
        );
        expect(result.severity, AppUpdateSeverity.required);
        expect(result.isDismissed, isFalse);
        expect(result.shouldPrompt, isTrue);
      },
    );

    test('decodes AppReleaseConfig from Firestore REST fields', () {
      final config = AppReleaseConfig.fromFirestoreFields({
        'latestVersion': {'stringValue': '1.2.0+5'},
        'minVersion': {'stringValue': '1.1.0'},
        'notes': {'stringValue': 'Fix sidebar'},
      });
      expect(config.latestVersion, '1.2.0+5');
      expect(config.minVersion, '1.1.0');
      expect(config.notes, 'Fix sidebar');
    });
  });
}
