import 'package:cinematex_core/cinematex_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local non-sensitive preferences storage backed by `SharedPreferences`.
final class AppPreferencesStorage {
  AppPreferencesStorage({SharedPreferencesAsync? prefs})
    : _prefs = prefs ?? SharedPreferencesAsync();

  static const String _activeProfileIdKey = 'cinematex_active_profile_id';
  static const String _defaultProfileIdKey = 'cinematex_default_profile_id';
  static const String _themePresetKey = 'cinematex_theme_preset';
  static const String _localeCodeKey = 'cinematex_locale_code';
  static const String _ftpHostKey = 'cinematex_ftp_host';
  static const String _ftpPortKey = 'cinematex_ftp_port';
  static const String _ftpPrefixKey = 'cinematex_ftp_prefix';
  static const String _hdrModeKey = 'cinematex_hdr_mode';
  static const String _dismissedUpdateVersionKey =
      'cinematex_dismissed_update_version';

  final SharedPreferencesAsync _prefs;

  Future<String?> readActiveProfileId() =>
      _prefs.getString(_activeProfileIdKey);

  Future<void> saveActiveProfileId(String profileId) =>
      _prefs.setString(_activeProfileIdKey, profileId);

  Future<void> clearActiveProfileId() => _prefs.remove(_activeProfileIdKey);

  Future<String?> readDefaultProfileId() =>
      _prefs.getString(_defaultProfileIdKey);

  Future<void> saveDefaultProfileId(String? profileId) {
    if (profileId == null || profileId.trim().isEmpty) {
      return _prefs.remove(_defaultProfileIdKey);
    }
    return _prefs.setString(_defaultProfileIdKey, profileId.trim());
  }

  Future<String?> readThemePreset() => _prefs.getString(_themePresetKey);

  Future<void> saveThemePreset(String presetName) =>
      _prefs.setString(_themePresetKey, presetName);

  Future<String?> readLocaleCode() => _prefs.getString(_localeCodeKey);

  Future<void> saveLocaleCode(String? localeCode) {
    if (localeCode == null || localeCode.isEmpty) {
      return _prefs.remove(_localeCodeKey);
    }
    return _prefs.setString(_localeCodeKey, localeCode);
  }

  Future<FtpConfig> readFtpConfig() async {
    final host = await _prefs.getString(_ftpHostKey);
    final port = await _prefs.getInt(_ftpPortKey);
    final prefix = await _prefs.getString(_ftpPrefixKey);
    return FtpConfig(
      host: (host == null || host.isEmpty) ? FtpConfig.defaultHost : host,
      port: port ?? FtpConfig.defaultPort,
      pathPrefix: prefix ?? '',
    );
  }

  Future<void> saveFtpConfig(FtpConfig config) async {
    await _prefs.setString(_ftpHostKey, config.host);
    await _prefs.setInt(_ftpPortKey, config.port);
    await _prefs.setString(_ftpPrefixKey, config.pathPrefix);
  }

  Future<String?> readHdrMode() => _prefs.getString(_hdrModeKey);

  Future<void> saveHdrMode(String mode) => _prefs.setString(_hdrModeKey, mode);

  Future<String?> readDismissedUpdateVersion() =>
      _prefs.getString(_dismissedUpdateVersionKey);

  Future<void> saveDismissedUpdateVersion(String version) =>
      _prefs.setString(_dismissedUpdateVersionKey, version);
}
