import 'dart:io';

import 'package:cinematex_app/ui/features/player/view_models/playback_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('classifyPlaybackError', () {
    test('classifies missing_file sentinel', () {
      final info = classifyPlaybackError('missing_file');
      expect(info.kind, PlaybackErrorKind.missingFile);
      expect(info.host, isNull);
    });

    test('classifies mpv ffmpeg TCP timeout and extracts host', () {
      final info = classifyPlaybackError(
        "tcp: Connection to tcp://mafreebox.freebox.fr:21 failed: Connexion terminée par expiration du délai d'attente",
      );
      expect(info.kind, PlaybackErrorKind.networkUnreachable);
      expect(info.host, 'mafreebox.freebox.fr');
    });

    test('classifies mpv FTP open failure with fallback host', () {
      final info = classifyPlaybackError(
        'ftp: FTP open failed',
        fallbackHost: 'mafreebox.freebox.fr',
      );
      expect(info.kind, PlaybackErrorKind.networkUnreachable);
      expect(info.host, 'mafreebox.freebox.fr');
    });

    test('classifies Media3 HTTP 502 / IO errors as networkUnreachable', () {
      final info = classifyPlaybackError(
        'ERROR_CODE_IO_BAD_HTTP_STATUS',
        fallbackHost: '192.168.1.254',
      );
      expect(info.kind, PlaybackErrorKind.networkUnreachable);
      expect(info.host, '192.168.1.254');
    });

    test('classifies Media3 NO_EXCEEDS_CAPABILITIES as unsupportedFormat', () {
      const raw =
          'MediaCodecVideoRenderer error, index=0, format=Format(1, null, null, video/dolby-vision, hev1.08.06, -1, und, [3840, 2076, -1.0, null], [-1, -1]), format_supported=NO_EXCEEDS_CAPABILITIES';
      final info = classifyPlaybackError(raw);
      expect(info.kind, PlaybackErrorKind.unsupportedFormat);
      expect(info.details, raw);
    });

    test('classifies unknown codec or demuxer error as generic', () {
      final info = classifyPlaybackError('Unsupported video codec');
      expect(info.kind, PlaybackErrorKind.generic);
      expect(info.details, 'Unsupported video codec');
    });
  });

  group('isFatalMpvLogError', () {
    test('ignores non-fatal ffmpeg CUDA hwdec probe errors', () {
      expect(
        isFatalMpvLogError(
          level: 'error',
          prefix: 'ffmpeg',
          text: 'cuda: cu->cuInit(0) failed -> CUDA_ERROR_NO_DEVICE: no CUDA-capable device is detected',
        ),
        isFalse,
      );
    });

    test('reports ffmpeg network root-cause errors', () {
      expect(
        isFatalMpvLogError(
          level: 'error',
          prefix: 'ffmpeg',
          text: 'tcp: Connection to tcp://mafreebox.freebox.fr:21 failed: Connection timed out',
        ),
        isTrue,
      );
      expect(
        isFatalMpvLogError(
          level: 'error',
          prefix: 'ffmpeg',
          text: 'ftp: FTP open failed',
        ),
        isTrue,
      );
    });

    test('reports stream and cplayer errors', () {
      expect(
        isFatalMpvLogError(
          level: 'error',
          prefix: 'cplayer',
          text: 'Failed to open ffmpeg://ftp://mafreebox.freebox.fr/movie.mkv.',
        ),
        isTrue,
      );
      expect(
        isFatalMpvLogError(
          level: 'error',
          prefix: 'stream',
          text: 'Cannot open file',
        ),
        isTrue,
      );
    });

    test('ignores non-error log levels', () {
      expect(
        isFatalMpvLogError(
          level: 'warn',
          prefix: 'cplayer',
          text: 'Failed to open something',
        ),
        isFalse,
      );
    });
  });

  group('probeFtpReachability', () {
    test('returns null when FTP TCP port is reachable', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      final result = await probeFtpReachability(
        'ftp://127.0.0.1:${server.port}/Freebox/movie.mkv',
        timeout: const Duration(seconds: 2),
      );
      expect(result, isNull);
    });

    test('returns networkUnreachable when FTP TCP port is closed', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final unusedPort = server.port;
      await server.close();

      final result = await probeFtpReachability(
        'ftp://127.0.0.1:$unusedPort/Freebox/movie.mkv',
        timeout: const Duration(seconds: 2),
      );
      expect(result, isNotNull);
      expect(result!.kind, PlaybackErrorKind.networkUnreachable);
      expect(result.host, '127.0.0.1');
    });

    test('skips non-FTP URIs', () async {
      final result = await probeFtpReachability('file:///tmp/video.mkv');
      expect(result, isNull);
    });
  });
}
