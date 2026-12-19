import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/playback_preferences.dart';
import 'android_media3_backend.dart';
import 'linux_libmpv_backend.dart';
import 'media_kit_backend.dart';

/// Platform-agnostic track metadata exposed to the player overlay.
@immutable
final class PlayerTrackInfo {
  const PlayerTrackInfo({required this.id, this.title, this.language});

  final String id;
  final String? title;
  final String? language;
}

/// Snapshot of available and selected audio/subtitle tracks.
typedef PlayerTracksSnapshot = ({
  List<PlayerTrackInfo> audio,
  List<PlayerTrackInfo> subtitles,
  String selectedAudioId,
  String selectedSubtitleId,
});

/// Platform-specific video player backend (Media3 on Android/TV, libmpv on Linux).
abstract interface class VideoPlayerBackend {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<bool> get completedStream;
  Stream<String> get errorStream;
  Stream<double> get volumeStream;
  Stream<PlayerTracksSnapshot> get tracksStream;

  List<PlayerTrackInfo> get audioTracks;
  List<PlayerTrackInfo> get subtitleTracks;
  String get selectedAudioId;
  String get selectedSubtitleId;
  bool get supportsHdrMode;

  Future<void> open(String uri, {int startPositionSec = 0});
  Future<void> playOrPause();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setAudioTrack(String id);
  Future<void> setSubtitleTrack(String id);
  Future<void> setExternalSubtitle(String uri);
  Future<void> applyHdrMode(HdrDisplayMode mode);

  Widget buildView(BuildContext context);
  Future<void> dispose();
}

/// Creates the native video backend for the current platform.
VideoPlayerBackend createVideoPlayerBackend() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidMedia3Backend();
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
    return LinuxLibmpvBackend();
  }
  return MediaKitBackend();
}
