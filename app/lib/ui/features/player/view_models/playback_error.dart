import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// High-level category for a video playback failure.
enum PlaybackErrorKind {
  /// No video file path is linked to the selected media or episode.
  missingFile,

  /// The local Freebox FTP server could not be reached (off-LAN, timeout, DNS).
  networkUnreachable,

  /// The device cannot decode the video/audio format (e.g. 4K Dolby Vision on
  /// an unsupported decoder).
  unsupportedFormat,

  /// Any other demuxer, codec, or stream playback failure.
  generic,
}

/// Structured playback error presented by `PlayerView` and `TvPlayerOverlay`.
@immutable
final class PlaybackErrorInfo {
  const PlaybackErrorInfo({required this.kind, this.host, this.details});

  const PlaybackErrorInfo.missingFile()
    : kind = PlaybackErrorKind.missingFile,
      host = null,
      details = null;

  const PlaybackErrorInfo.networkUnreachable({this.host, this.details})
    : kind = PlaybackErrorKind.networkUnreachable;

  const PlaybackErrorInfo.unsupportedFormat({this.details})
    : kind = PlaybackErrorKind.unsupportedFormat,
      host = null;

  final PlaybackErrorKind kind;
  final String? host;
  final String? details;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PlaybackErrorInfo &&
            other.kind == kind &&
            other.host == host &&
            other.details == details;
  }

  @override
  int get hashCode => Object.hash(kind, host, details);
}

final RegExp _uriHostPattern = RegExp(
  r'(?:tcp|ftp|https?)://(?:[^@\s/]+@)?([^:/\s]+)',
  caseSensitive: false,
);

const List<String> _networkErrorPatterns = <String>[
  'ftp_unreachable',
  'tcp:',
  'connection refused',
  'connection timed out',
  'timed out',
  "délai d'attente",
  'cannot open control connection',
  'ftp open failed',
  'failed host lookup',
  'no route to host',
  'network is unreachable',
  'host is down',
  'socketexception',
  '502 bad gateway',
  '504 gateway timeout',
  'error_code_io_network_connection_failed',
  'error_code_io_network_connection_timeout',
  'error_code_io_bad_http_status',
];

const List<String> _unsupportedFormatPatterns = <String>[
  'no_exceeds_capabilities',
  'no_unsupported_type',
  'error_code_decoding_format_exceeds_capabilities',
  'error_code_decoding_format_unsupported',
  'error_code_decoder_init_failed',
];

/// Classifies a raw backend error message into a user-facing [PlaybackErrorInfo].
PlaybackErrorInfo classifyPlaybackError(
  String rawError, {
  String? fallbackHost,
}) {
  final trimmed = rawError.trim();
  if (trimmed == 'missing_file') {
    return const PlaybackErrorInfo.missingFile();
  }

  final lower = trimmed.toLowerCase();
  final isNetworkError = _networkErrorPatterns.any(lower.contains);
  if (isNetworkError) {
    final extractedHost = _extractHost(trimmed) ?? fallbackHost;
    return PlaybackErrorInfo.networkUnreachable(
      host: extractedHost,
      details: trimmed,
    );
  }

  final isUnsupportedFormat = _unsupportedFormatPatterns.any(lower.contains);
  if (isUnsupportedFormat) {
    return PlaybackErrorInfo.unsupportedFormat(details: trimmed);
  }

  return PlaybackErrorInfo(kind: PlaybackErrorKind.generic, details: trimmed);
}

/// Returns `true` if a `libmpv` log entry should be surfaced as a fatal
/// playback error.
///
/// `libmpv` / FFmpeg routinely emits `error`-level logs under `prefix: 'ffmpeg'`
/// during non-fatal hardware-decoder probing (e.g. `cuda: cu->cuInit(0) failed
/// -> CUDA_ERROR_NO_DEVICE` when no NVIDIA GPU is present) before transparently
/// falling back to another decoder. For `ffmpeg` logs, only surface network /
/// connection root-cause errors so they precede `cplayer`'s generic
/// `Failed to open ...` message; actual playback failures still arrive via
/// `stream`, `cplayer`, or `player.stream.error`.
bool isFatalMpvLogError({
  required String level,
  required String prefix,
  required String text,
}) {
  if (level != 'error') return false;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;

  if (prefix == 'stream' || prefix == 'cplayer') {
    return true;
  }

  if (prefix == 'ffmpeg') {
    final lower = trimmed.toLowerCase();
    return _networkErrorPatterns.any(lower.contains);
  }

  return false;
}

String? _extractHost(String message) {
  final match = _uriHostPattern.firstMatch(message);
  final host = match?.group(1)?.trim();
  if (host == null || host.isEmpty) return null;
  return host;
}

/// Performs a fast TCP handshake against an `ftp://` endpoint before launching
/// the native video player, so off-LAN failures surface in a few seconds
/// instead of waiting for the OS TCP SYN timeout (~2 minutes).
///
/// Returns `null` when reachable (or when [url] is not an `ftp://` URI),
/// or a [PlaybackErrorInfo] of kind [PlaybackErrorKind.networkUnreachable].
Future<PlaybackErrorInfo?> probeFtpReachability(
  String url, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  if (kIsWeb) return null;

  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme.toLowerCase() != 'ftp' || uri.host.isEmpty) {
    return null;
  }

  final port = uri.hasPort ? uri.port : 21;
  try {
    final socket = await Socket.connect(uri.host, port, timeout: timeout);
    socket.destroy();
    return null;
  } on SocketException catch (e) {
    return PlaybackErrorInfo.networkUnreachable(
      host: uri.host,
      details: e.message.isNotEmpty ? e.message : e.toString(),
    );
  } on TimeoutException {
    return PlaybackErrorInfo.networkUnreachable(
      host: uri.host,
      details: 'Connection timed out after ${timeout.inSeconds}s',
    );
  }
}
