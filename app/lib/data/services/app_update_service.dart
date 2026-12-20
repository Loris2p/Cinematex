import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core_providers.dart';

/// Severity of an application update check result.
enum AppUpdateSeverity {
  /// Installed version is up to date.
  upToDate,

  /// A newer version exists, but the user can dismiss the prompt.
  optional,

  /// Installed version is below `minVersion` and must be updated.
  required,
}

/// Remote release metadata stored in Firestore at `config/app`.
final class AppReleaseConfig {
  const AppReleaseConfig({
    required this.latestVersion,
    this.minVersion,
    this.notes,
  });

  final String latestVersion;
  final String? minVersion;
  final String? notes;

  factory AppReleaseConfig.fromFirestoreFields(Map<String, Object?> fields) {
    final map = FirestoreCodec.fromFirestoreFields(fields);
    final latest = _readNonEmptyString(map['latestVersion']) ?? '';
    final min = _readNonEmptyString(map['minVersion']);
    final notes = _readNonEmptyString(map['notes']);
    return AppReleaseConfig(
      latestVersion: latest,
      minVersion: min,
      notes: notes,
    );
  }

  static String? _readNonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Outcome of comparing the installed app version with Firestore `config/app`.
final class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.latestVersion,
    required this.severity,
    this.minVersion,
    this.notes,
    this.isDismissed = false,
  });

  final String currentVersion;
  final String latestVersion;
  final String? minVersion;
  final String? notes;
  final AppUpdateSeverity severity;
  final bool isDismissed;

  bool get hasUpdate => severity != AppUpdateSeverity.upToDate;

  bool get shouldPrompt =>
      severity == AppUpdateSeverity.required ||
      (severity == AppUpdateSeverity.optional && !isDismissed);

  AppUpdateCheckResult copyWith({bool? isDismissed}) {
    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      minVersion: minVersion,
      notes: notes,
      severity: severity,
      isDismissed: isDismissed ?? this.isDismissed,
    );
  }
}

final class _ParsedVersion {
  const _ParsedVersion(this.major, this.minor, this.patch, this.build);

  final int major;
  final int minor;
  final int patch;
  final int? build;

  static _ParsedVersion parse(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }

    int? build;
    final plusIndex = cleaned.indexOf('+');
    if (plusIndex >= 0) {
      build = int.tryParse(cleaned.substring(plusIndex + 1).trim());
      cleaned = cleaned.substring(0, plusIndex);
    }

    final dashIndex = cleaned.indexOf('-');
    if (dashIndex >= 0) {
      cleaned = cleaned.substring(0, dashIndex);
    }

    final parts = cleaned.split('.');
    final major = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0;
    final minor = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final patch = parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
    return _ParsedVersion(major, minor, patch, build);
  }
}

/// Compares [current] against [target] using SemVer (`major.minor.patch`)
/// and an optional `+build` suffix.
///
/// Returns `< 0` when [current] is older than [target], `0` when equal, and
/// `> 0` when newer. If `major.minor.patch` match and [target] does not specify
/// a `+build` number, returns `0` to avoid false positives.
int compareAppVersion(String current, String target) {
  final a = _ParsedVersion.parse(current);
  final b = _ParsedVersion.parse(target);

  final majorCmp = a.major.compareTo(b.major);
  if (majorCmp != 0) return majorCmp;

  final minorCmp = a.minor.compareTo(b.minor);
  if (minorCmp != 0) return minorCmp;

  final patchCmp = a.patch.compareTo(b.patch);
  if (patchCmp != 0) return patchCmp;

  if (b.build != null) {
    return (a.build ?? 0).compareTo(b.build!);
  }
  return 0;
}

/// Formats a raw version string with a leading `v` if absent.
String formatDisplayVersion(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) return trimmed;
  return 'v$trimmed';
}

/// Evaluates whether the installed [currentVersion] needs an update based on
/// [remote] Firestore config and an optional [dismissedVersion].
AppUpdateCheckResult evaluateAppUpdate({
  required String currentVersion,
  required AppReleaseConfig remote,
  String? dismissedVersion,
}) {
  final minVersion = remote.minVersion;
  if (minVersion != null &&
      minVersion.isNotEmpty &&
      compareAppVersion(currentVersion, minVersion) < 0) {
    final targetLatest = remote.latestVersion.isNotEmpty
        ? remote.latestVersion
        : minVersion;
    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      latestVersion: targetLatest,
      minVersion: minVersion,
      notes: remote.notes,
      severity: AppUpdateSeverity.required,
      isDismissed: false,
    );
  }

  if (remote.latestVersion.isNotEmpty &&
      compareAppVersion(currentVersion, remote.latestVersion) < 0) {
    final dismissed =
        dismissedVersion != null &&
        dismissedVersion.trim() == remote.latestVersion.trim();
    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      latestVersion: remote.latestVersion,
      minVersion: minVersion,
      notes: remote.notes,
      severity: AppUpdateSeverity.optional,
      isDismissed: dismissed,
    );
  }

  return AppUpdateCheckResult(
    currentVersion: currentVersion,
    latestVersion: remote.latestVersion.isNotEmpty
        ? remote.latestVersion
        : currentVersion,
    minVersion: minVersion,
    notes: remote.notes,
    severity: AppUpdateSeverity.upToDate,
    isDismissed: false,
  );
}

/// Reads `config/app` from Firestore. Returns `null` if the document is missing
/// or does not contain a version field.
Future<AppReleaseConfig?> fetchRemoteReleaseConfig(
  FirestoreClient client,
) async {
  final doc = await client.getDocument('config/app');
  if (doc == null) return null;
  final config = AppReleaseConfig.fromFirestoreFields(doc.fields);
  if (config.latestVersion.isEmpty && (config.minVersion ?? '').isEmpty) {
    return null;
  }
  return config;
}

/// Riverpod ViewModel managing the Firestore-backed app update check.
class AppUpdateViewModel extends AsyncNotifier<AppUpdateCheckResult?> {
  @override
  Future<AppUpdateCheckResult?> build() => _checkSafely();

  Future<AppUpdateCheckResult?> _checkSafely() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isEmpty) return null;
      final current = info.buildNumber.isEmpty
          ? info.version
          : '${info.version}+${info.buildNumber}';

      final client = ref.read(firestoreClientProvider);
      final remote = await fetchRemoteReleaseConfig(client);
      if (remote == null) return null;

      final prefs = ref.read(appPreferencesStorageProvider);
      final dismissed = await prefs.readDismissedUpdateVersion();

      return evaluateAppUpdate(
        currentVersion: current,
        remote: remote,
        dismissedVersion: dismissed,
      );
    } catch (_) {
      // Fail-silent on network/Firestore errors so startup is never disrupted.
      return null;
    }
  }

  /// Persists the current optional update as dismissed so the dialog is not
  /// shown again for this exact version.
  Future<void> dismissOptionalUpdate() async {
    final current = state.asData?.value;
    if (current == null || current.severity != AppUpdateSeverity.optional) {
      return;
    }
    await ref
        .read(appPreferencesStorageProvider)
        .saveDismissedUpdateVersion(current.latestVersion);
    state = AsyncData(current.copyWith(isDismissed: true));
  }

  /// Manually re-runs the remote version check (e.g. from Settings).
  Future<void> recheck() async {
    state = const AsyncLoading();
    state = AsyncData(await _checkSafely());
  }
}

/// Application update check state provider.
final appUpdateViewModelProvider =
    AsyncNotifierProvider<AppUpdateViewModel, AppUpdateCheckResult?>(
      AppUpdateViewModel.new,
    );
