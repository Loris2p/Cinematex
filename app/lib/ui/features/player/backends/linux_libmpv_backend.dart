import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/playback_preferences.dart';
import 'video_player_backend.dart';

/// Standalone native Linux video backend powered directly by `libmpv` +
/// `FlTextureGL` in `linux/runner/linux_mpv_player.cc` (without `media_kit`).
///
/// The C++ runner owns `mpv_handle*` exclusively, defers `mpv_render_context`
/// creation to `FlTextureGL::populate` on Flutter's raster thread (Impeller
/// compatible), and only executes `loadfile` once the hardware render context
/// is attached.
class LinuxLibmpvBackend implements VideoPlayerBackend {
  LinuxLibmpvBackend({MethodChannel? channel})
    : _channel = channel ?? defaultChannel {
    _ensureChannelHandler(_channel);
  }

  static const MethodChannel defaultChannel = MethodChannel(
    'dev.cinematex.app/linux_mpv_player',
  );

  static final Map<MethodChannel, Map<int, LinuxLibmpvBackend>>
  _instancesByChannel = {};

  final MethodChannel _channel;
  final ValueNotifier<int?> _textureId = ValueNotifier<int?>(null);
  final ValueNotifier<Size?> _videoSize = ValueNotifier<Size?>(null);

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

  Completer<int>? _createCompleter;
  List<PlayerTrackInfo> _audioTracks = const [];
  List<PlayerTrackInfo> _subtitleTracks = const [];
  String _selectedAudioId = 'auto';
  String _selectedSubtitleId = 'no';
  bool _lastCompleted = false;
  bool _disposed = false;

  static void _ensureChannelHandler(MethodChannel channel) {
    _instancesByChannel.putIfAbsent(channel, () => <int, LinuxLibmpvBackend>{});
    channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (args is! Map) return null;
      final id = (args['textureId'] as num?)?.toInt();
      if (id == null) return null;
      final backend = _instancesByChannel[channel]?[id];
      if (backend == null || backend._disposed) return null;
      backend.handleNativeCall(call);
      return null;
    });
  }

  /// Processes a native→Dart callback (`onState`, `onTracks`, `onError`, `onResize`).
  @visibleForTesting
  void handleNativeCall(MethodCall call) {
    if (_disposed) return;
    final args = call.arguments;
    if (args is! Map) return;
    switch (call.method) {
      case 'onState':
        _handleState(args);
      case 'onTracks':
        _handleTracks(args);
      case 'onError':
        final message = args['message']?.toString().trim() ?? '';
        if (message.isNotEmpty && !_errorController.isClosed) {
          _errorController.add(message);
        }
      case 'onResize':
        final width = (args['width'] as num?)?.toDouble();
        final height = (args['height'] as num?)?.toDouble();
        if (width != null && height != null && width > 0 && height > 0) {
          _videoSize.value = Size(width, height);
        }
    }
  }

  void _handleState(Map<dynamic, dynamic> raw) {
    final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
    final durMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
    final playing = raw['playing'] as bool? ?? false;
    final buffering = raw['buffering'] as bool? ?? false;
    final completed = raw['completed'] as bool? ?? false;
    final volume = (raw['volume'] as num?)?.toDouble() ?? 100.0;

    if (!_positionController.isClosed) {
      _positionController.add(Duration(milliseconds: posMs));
    }
    if (!_durationController.isClosed) {
      _durationController.add(Duration(milliseconds: durMs));
    }
    if (!_playingController.isClosed) {
      _playingController.add(playing);
    }
    if (!_bufferingController.isClosed) {
      _bufferingController.add(buffering);
    }
    if (!_volumeController.isClosed) {
      _volumeController.add(volume);
    }
    if (completed != _lastCompleted) {
      _lastCompleted = completed;
      if (!_completedController.isClosed) {
        _completedController.add(completed);
      }
    }
  }

  void _handleTracks(Map<dynamic, dynamic> raw) {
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
    if (!_tracksController.isClosed) {
      _tracksController.add((
        audio: _audioTracks,
        subtitles: _subtitleTracks,
        selectedAudioId: _selectedAudioId,
        selectedSubtitleId: _selectedSubtitleId,
      ));
    }
  }

  Future<int> _ensureCreated() async {
    final existing = _textureId.value;
    if (existing != null) return existing;
    if (_createCompleter != null) return _createCompleter!.future;

    final completer = Completer<int>();
    _createCompleter = completer;

    try {
      final id = await _channel.invokeMethod<int>('create');
      if (id == null) {
        throw StateError('LinuxLibmpvPlayer plugin returned null textureId.');
      }
      if (_disposed) {
        unawaited(
          _channel.invokeMethod<void>('dispose', <String, Object>{
            'textureId': id,
          }),
        );
        completer.complete(id);
        return id;
      }
      _instancesByChannel[_channel]?[id] = this;
      _textureId.value = id;
      completer.complete(id);
      return id;
    } catch (error, stackTrace) {
      _createCompleter = null;
      completer.completeError(error, stackTrace);
      rethrow;
    }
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
  bool get supportsHdrMode => true;

  @override
  Future<void> open(String uri, {int startPositionSec = 0}) async {
    final id = await _ensureCreated();
    if (_disposed) return;
    _lastCompleted = false;
    final mediaUri = uri.startsWith('ftp://') ? 'ffmpeg://$uri' : uri;
    await _channel.invokeMethod<void>('open', <String, Object>{
      'textureId': id,
      'uri': mediaUri,
      'startPositionSec': startPositionSec,
    });
  }

  @override
  Future<void> playOrPause() async {
    final id = _textureId.value;
    if (id == null || _disposed) return;
    await _channel.invokeMethod<void>('playOrPause', <String, Object>{
      'textureId': id,
    });
  }

  @override
  Future<void> pause() async {
    final id = _textureId.value;
    if (id == null || _disposed) return;
    await _channel.invokeMethod<void>('pause', <String, Object>{
      'textureId': id,
    });
  }

  @override
  Future<void> seek(Duration position) async {
    final id = _textureId.value;
    if (id == null || _disposed) return;
    await _channel.invokeMethod<void>('seek', <String, Object>{
      'textureId': id,
      'positionMs': position.inMilliseconds,
    });
  }

  @override
  Future<void> setVolume(double volume) async {
    final id = _textureId.value;
    if (id == null || _disposed) return;
    await _channel.invokeMethod<void>('setVolume', <String, Object>{
      'textureId': id,
      'volume': volume,
    });
  }

  @override
  Future<void> setAudioTrack(String id) async {
    final textureId = _textureId.value;
    if (textureId == null || _disposed) return;
    await _channel.invokeMethod<void>('setAudioTrack', <String, Object>{
      'textureId': textureId,
      'id': id,
    });
  }

  @override
  Future<void> setSubtitleTrack(String id) async {
    final textureId = _textureId.value;
    if (textureId == null || _disposed) return;
    await _channel.invokeMethod<void>('setSubtitleTrack', <String, Object>{
      'textureId': textureId,
      'id': id,
    });
  }

  @override
  Future<void> setExternalSubtitle(String uri) async {
    final textureId = _textureId.value;
    if (textureId == null || _disposed) return;
    final subUri = uri.startsWith('ftp://') ? 'ffmpeg://$uri' : uri;
    await _channel.invokeMethod<void>('setExternalSubtitle', <String, Object>{
      'textureId': textureId,
      'uri': subUri,
    });
  }

  @override
  Future<void> applyHdrMode(HdrDisplayMode mode) async {
    final textureId = await _ensureCreated();
    if (_disposed) return;
    await _channel.invokeMethod<void>('applyHdrMode', <String, Object>{
      'textureId': textureId,
      'mode': mode.name,
    });
  }

  @override
  Widget buildView(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: ValueListenableBuilder<int?>(
        valueListenable: _textureId,
        builder: (context, id, _) {
          if (id == null) {
            return const SizedBox.expand();
          }
          return ValueListenableBuilder<Size?>(
            valueListenable: _videoSize,
            builder: (context, size, _) {
              final texture = Texture(
                textureId: id,
                filterQuality: FilterQuality.high,
              );
              if (size == null || size.width <= 0 || size.height <= 0) {
                return Center(child: texture);
              }
              return Center(
                child: AspectRatio(
                  aspectRatio: size.width / size.height,
                  child: texture,
                ),
              );
            },
          );
        },
      ),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    final id = _textureId.value;
    if (id != null) {
      _instancesByChannel[_channel]?.remove(id);
      try {
        await _channel.invokeMethod<void>('dispose', <String, Object>{
          'textureId': id,
        });
      } on MissingPluginException {
        // Ignore in headless unit tests.
      }
    }

    _textureId.dispose();
    _videoSize.dispose();
    await _positionController.close();
    await _durationController.close();
    await _playingController.close();
    await _bufferingController.close();
    await _completedController.close();
    await _errorController.close();
    await _volumeController.close();
    await _tracksController.close();
  }
}
