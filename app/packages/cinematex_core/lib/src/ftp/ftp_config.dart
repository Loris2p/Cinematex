/// Local LAN Freebox FTP server configuration (anonymous LAN mode by default).
final class FtpConfig {
  const FtpConfig({
    this.host = defaultHost,
    this.port = defaultPort,
    this.pathPrefix = '',
  });

  /// Default Freebox LAN hostname.
  static const String defaultHost = 'mafreebox.freebox.fr';

  /// Standard FTP control port.
  static const int defaultPort = 21;

  /// Hostname or IP address of the local Freebox FTP server.
  final String host;

  /// FTP port (defaults to `21`).
  final int port;

  /// Optional path prefix prepended to relative/Freebox file paths.
  final String pathPrefix;

  FtpConfig copyWith({String? host, int? port, String? pathPrefix}) {
    return FtpConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      pathPrefix: pathPrefix ?? this.pathPrefix,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FtpConfig &&
            other.host == host &&
            other.port == port &&
            other.pathPrefix == pathPrefix);
  }

  @override
  int get hashCode => Object.hash(host, port, pathPrefix);
}
