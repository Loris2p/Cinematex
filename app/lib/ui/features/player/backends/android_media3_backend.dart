import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/playback_preferences.dart';
import 'video_player_backend.dart';

/// Native Android / Android TV backend powered by Media3 ExoPlayer (`PlatformView`)
/// and the loopback FTP-to-HTTP Range proxy in `MainActivity.kt`.
class AndroidMedia3Backend implements VideoPlayerBackend {
  final Completer<int> _viewIdCompleter = Completer<int>();
  MethodChannel? _methodChannel;
  StreamSubscription<dynamic>? _eventSub;

  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _bufferingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<PlayerTracksSnapshot> _tracksController =
      StreamController<PlayerTracksSnapshot>.broadcast();

  List<PlayerTrackInfo> _audioTracks = const [];
  List<PlayerTrackInfo> _subtitleTracks = const [];
  String _selectedAudioId = 'auto';
  String _selectedSubtitleId = 'no';
  String? _lastError;
  bool _lastCompleted = false;
  bool _disposed = false;

  void _onPlatformViewCreated(int viewId) {
    if (_disposed || _viewIdCompleter.isCompleted) return;
    _methodChannel = MethodChannel('dev.cinematex.app/media3_player_$viewId');
    final events = EventChannel(
      'dev.cinematex.app/media3_player_events_$viewId',
    );
    _eventSub = events.receiveBroadcastStream().listen(_handleEvent);
    _viewIdCompleter.complete(viewId);
  }

  void _handleEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
    final durMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
    final playing = raw['playing'] as bool? ?? false;
    final buffering = raw['buffering'] as bool? ?? false;
    final completed = raw['completed'] as bool? ?? false;
    final error = raw['error'] as String?;

    _positionController.add(Duration(milliseconds: posMs));
    _durationController.add(Duration(milliseconds: durMs));
    _playingController.add(playing);
    _bufferingController.add(buffering);

    if (completed != _lastCompleted) {
      _lastCompleted = completed;
      _completedController.add(completed);
    }

    if (error != null && error.isNotEmpty && error != _lastError) {
      _lastError = error;
      _errorController.add(error);
    } else if (error == null) {
      _lastError = null;
    }

    final rawAudio = raw['audioTracks'] as List<dynamic>? ?? const [];
    final rawSubs = raw['subtitleTracks'] as List<dynamic>? ?? const [];
    _audioTracks = [
      for (final item in rawAudio)
        if (item is Map)
          PlayerTrackInfo(
            id: item['id']?.toString() ?? '',
            title: item['title']?.toString(),
            language: item['language']?.toString(),
          ),
    ];
    _subtitleTracks = [
      for (final item in rawSubs)
        if (item is Map)
          PlayerTrackInfo(
            id: item['id']?.toString() ?? '',
            title: item['title']?.toString(),
            language: item['language']?.toString(),
          ),
    ];
    _selectedAudioId = raw['selectedAudioId']?.toString() ?? 'auto';
    _selectedSubtitleId = raw['selectedSubtitleId']?.toString() ?? 'no';
    _tracksController.add((
      audio: _audioTracks,
      subtitles: _subtitleTracks,
      selectedAudioId: _selectedAudioId,
      selectedSubtitleId: _selectedSubtitleId,
    ));
  }

  Future<MethodChannel> _channel() async {
    await _viewIdCompleter.future;
    return _methodChannel!;
  }

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get bufferingStream => _bufferingController.stream;

  @override
  Stream<bool> get completedStream => _completedController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  @override
  Stream<double> get volumeStream => _volumeController.stream;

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
  bool get supportsHdrMode => false;

  @override
  Future<void> open(String uri, {int startPositionSec = 0}) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('open', {
      'url': uri,
      'startPositionMs': startPositionSec * 1000,
    });
  }

  @override
  Future<void> playOrPause() async {
    final ch = await _channel();
    await ch.invokeMethod<void>('playOrPause');
  }

  @override
  Future<void> pause() async {
    final ch = await _channel();
    await ch.invokeMethod<void>('pause');
  }

  @override
  Future<void> seek(Duration position) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('seekTo', {
      'positionMs': position.inMilliseconds,
    });
  }

  @override
  Future<void> setVolume(double volume) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('setVolume', {'volume': volume});
    _volumeController.add(volume);
  }

  @override
  Future<void> setAudioTrack(String id) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('setAudioTrack', {'id': id});
  }

  @override
  Future<void> setSubtitleTrack(String id) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('setSubtitleTrack', {'id': id});
  }

  @override
  Future<void> setExternalSubtitle(String uri) async {
    final ch = await _channel();
    await ch.invokeMethod<void>('setExternalSubtitle', {'url': uri});
  }

  @override
  Future<void> applyHdrMode(HdrDisplayMode mode) async {
    // Handled natively by Android Media3 / display hardware.
  }

  @override
  Widget buildView(BuildContext context) {
    const viewType = 'dev.cinematex.app/media3_player';
    return PlatformViewLink(
      viewType: viewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        );
      },
      onCreatePlatformView: (params) {
        final controller = PlatformViewsService.initSurfaceAndroidView(
          id: params.id,
          viewType: viewType,
          layoutDirection: TextDirection.ltr,
          creationParamsCodec: const StandardMessageCodec(),
        );
        controller.addOnPlatformViewCreatedListener((id) {
          params.onPlatformViewCreated(id);
          _onPlatformViewCreated(id);
        });
        unawaited(controller.create());
        return controller;
      },
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _eventSub?.cancel();
    await Future.wait([
      _positionController.close(),
      _durationController.close(),
      _playingController.close(),
      _bufferingController.close(),
      _completedController.close(),
      _errorController.close(),
      _volumeController.close(),
      _tracksController.close(),
    ]);
  }
}
