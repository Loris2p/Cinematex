import 'ftp_config.dart';

/// Builds properly UTF-8 percent-encoded local FTP URLs for `media_kit` / `mpv`.
final class FtpUrlBuilder {
  const FtpUrlBuilder({this.config = const FtpConfig()});

  /// Active FTP server configuration.
  final FtpConfig config;

  /// Converts a Freebox disk [filePath] (e.g. `/Disque dur/Films/Été 2026 [1080p].mkv`)
  /// into a valid `ftp://` URL with each path segment UTF-8 percent-encoded.
  ///
  /// If [filePath] already starts with `ftp://`, `http://` or `https://`,
  /// it is returned unchanged.
  String buildUrl(String filePath) {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(filePath, 'filePath', 'must not be empty');
    }

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('ftp://') ||
        lower.startsWith('http://') ||
        lower.startsWith('https://')) {
      return trimmed;
    }

    final host = config.host.trim();
    if (host.isEmpty) {
      throw StateError('FTP host must not be empty');
    }

    final normalizedPrefix = config.pathPrefix.replaceAll('\\', '/');
    final normalizedPath = trimmed.replaceAll('\\', '/');

    final rawSegments = <String>[
      ...normalizedPrefix.split('/'),
      ...normalizedPath.split('/'),
    ].where((segment) => segment.isNotEmpty);

    final encodedPath = rawSegments.map(Uri.encodeComponent).join('/');
    final authority = config.port == FtpConfig.defaultPort
        ? host
        : '$host:${config.port}';

    return 'ftp://$authority/$encodedPath';
  }
}
