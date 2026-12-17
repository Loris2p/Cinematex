import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/services/playback_preferences.dart';
import '../view_models/playback_error.dart';
import '../view_models/player_platform_profile.dart';
import 'video_player_backend.dart';

/// `media_kit` (`libmpv`) backend used on Linux (and desktop targets).
class MediaKitBackend implements VideoPlayerBackend {
  MediaKitBackend() {
    _player = mk.Player(
      configuration: const mk.PlayerConfiguration(
        logLevel: kDebugMode ? mk.MPVLogLevel.warn : mk.MPVLogLevel.error,
        protocolWhitelist: [
          'udp',
          'rtp',
          'tcp',
          'tls',
          'data',
          'file',
          'http',
          'https',
          'crypto',
          'ftp',
        ],
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: PlayerPlatformProfile.videoControllerConfig(),
    );

    _subscriptions.add(
      _player.stream.tracks.listen((tracks) {
        _audioTracks = [
          for (final t in tracks.audio)
            if (t.id != 'auto' && t.id != 'no')
              PlayerTrackInfo(id: t.id, title: t.title, language: t.language),
        ];
        _subtitleTracks = [
          for (final t in tracks.subtitle)
            if (t.id != 'auto' && t.id != 'no')
              PlayerTrackInfo(id: t.id, title: t.title, language: t.language),
        ];
        _emitTracks();
      }),
    );

    _subscriptions.add(
      _player.stream.track.listen((track) {
        _selectedAudioId = track.audio.id;
        _selectedSubtitleId = track.subtitle.id;
        _emitTracks();
      }),
    );

    _subscriptions.add(
      _player.stream.duration.listen((dur) {
        final pending = _pendingStartPositionSec;
        if (pending > 0 && dur > Duration.zero) {
          _pendingStartPositionSec = 0;
          final targetSec = pending.clamp(
            0,
            dur.inSeconds > 5 ? dur.inSeconds - 3 : dur.inSeconds,
          );
          if (targetSec > 0) {
            unawaited(_player.seek(Duration(seconds: targetSec)));
          }
        }
      }),
    );

    _subscriptions.add(_player.stream.error.listen(_reportError));

    _subscriptions.add(
      _player.stream.log.listen((entry) {
        if (kDebugMode) {
          debugPrint('[mpv ${entry.level}/${entry.prefix}] ${entry.text}');
        }
        if (isFatalMpvLogError(
          level: entry.level,
          prefix: entry.prefix,
          text: entry.text,
        )) {
          _reportError(entry.text);
        }
      }),
    );
  }

  late final mk.Player _player;
  late final VideoController _videoController;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  final StreamController<PlayerTracksSnapshot> _tracksController =
      StreamController<PlayerTracksSnapshot>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  List<PlayerTrackInfo> _audioTracks = const [];
  List<PlayerTrackInfo> _subtitleTracks = const [];
  String _selectedAudioId = 'auto';
  String _selectedSubtitleId = 'no';
  int _pendingStartPositionSec = 0;
  bool _configured = false;
  bool _hasReportedErrorForCurrentOpen = false;

  void _reportError(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty || _errorController.isClosed) return;
    // Keep the first specific root-cause error (e.g. `tcp: Connection ... failed`)
    // instead of overwriting it with the generic `Failed to open ffmpeg://...` log.
    if (_hasReportedErrorForCurrentOpen) return;
    _hasReportedErrorForCurrentOpen = true;
    _errorController.add(trimmed);
  }

  void _emitTracks() {
    if (_tracksController.isClosed) return;
    _tracksController.add((
      audio: _audioTracks,
      subtitles: _subtitleTracks,
      selectedAudioId: _selectedAudioId,
      selectedSubtitleId: _selectedSubtitleId,
    ));
  }

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get errorStream => _errorController.stream;

  @override
  Stream<double> get volumeStream => _player.stream.volume;

  @override
  Stream<PlayerTracksSnapshot> get tracksStream => _tracksController.stream;

  @override
  List<PlayerTrackInfo> get audioTracks => _audioTracks;

  @override
  List<PlayerTrackInfo> get subtitleTracks => _subtitleTracks;

  @override
  String get selectedAudioId => _selectedAudioId;

  @override
  String get selectedSubtitleId => _selectedSubtitleId;

  @override
  bool get supportsHdrMode => true;

  @override
  Future<void> open(String uri, {int startPositionSec = 0}) async {
    await _videoController.platform.future;
    if (!_configured) {
      final platform = _player.platform;
      if (platform is mk.NativePlayer) {
        await PlayerPlatformProfile.configureNativePlayer(
          platform,
          isAndroidTv: false,
        );
      }
      _configured = true;
    }

    // Prefix `ftp://` with `ffmpeg://` so media_kit's URIParser leaves raw UTF-8
    // segments intact for FFmpeg's libavformat/ftp.c.
    _hasReportedErrorForCurrentOpen = false;
    _pendingStartPositionSec = startPositionSec;
    final mediaUri = uri.startsWith('ftp://') ? 'ffmpeg://$uri' : uri;
    await _player.open(mk.Media(mediaUri));
  }

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setAudioTrack(String id) {
    final track = _player.state.tracks.audio.firstWhere(
      (t) => t.id == id,
      orElse: mk.AudioTrack.auto,
    );
    return _player.setAudioTrack(track);
  }

  @override
  Future<void> setSubtitleTrack(String id) {
    if (id == 'no') {
      return _player.setSubtitleTrack(mk.SubtitleTrack.no());
    }
    final track = _player.state.tracks.subtitle.firstWhere(
      (t) => t.id == id,
      orElse: mk.SubtitleTrack.no,
    );
    return _player.setSubtitleTrack(track);
  }

  @override
  Future<void> setExternalSubtitle(String uri) {
    final subUri = uri.startsWith('ftp://') ? 'ffmpeg://$uri' : uri;
    return _player.setSubtitleTrack(mk.SubtitleTrack.uri(subUri));
  }

  @override
  Future<void> applyHdrMode(HdrDisplayMode mode) async {
    final platform = _player.platform;
    if (platform is! mk.NativePlayer) return;
    await PlayerPlatformProfile.applyHdrMode(platform, mode);
  }

  @override
  Widget buildView(BuildContext context) {
    return Video(
      controller: _videoController,
      controls: null,
      filterQuality: FilterQuality.high,
    );
  }

  @override
  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    await _tracksController.close();
    await _errorController.close();
    await _player.dispose();
  }
}
