import 'ftp_config.dart';

/// Builds local Freebox FTP URLs for `media_kit` / `libmpv` / `mpv`.
final class FtpUrlBuilder {
  const FtpUrlBuilder({this.config = const FtpConfig()});

  /// Active FTP server configuration.
  final FtpConfig config;

  /// Converts a Freebox disk [filePath] (e.g. `/Freebox/Téléchargements/Film.mkv`)
  /// into a `ftp://` URL.
  ///
  /// By default (`percentEncode: false`), path segments are preserved as raw UTF-8
  /// because FFmpeg's `libavformat/ftp.c` (used by `media_kit` on Android and
  /// Windows) forwards the path verbatim to FTP `SIZE`/`RETR` without decoding
  /// `%XX` sequences. Set [percentEncode] to `true` when strict RFC 3986
  /// percent-encoding is required.
  ///
  /// If [filePath] already starts with `ftp://`, `http://` or `https://`,
  /// it is returned unchanged.
  String buildUrl(String filePath, {bool percentEncode = false}) {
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

    final path = percentEncode
        ? rawSegments.map(Uri.encodeComponent).join('/')
        : rawSegments.join('/');
    final authority = config.port == FtpConfig.defaultPort
        ? host
        : '$host:${config.port}';

    return 'ftp://$authority/$path';
  }
}
