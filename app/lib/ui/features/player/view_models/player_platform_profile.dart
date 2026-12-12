import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/services/playback_preferences.dart';

/// Platform-tuned libmpv / [VideoController] configuration.
///
/// Separates Android / Android TV hardware-decoding & tone-mapping tuning from
/// Linux desktop tuning (leaving other platforms on safe defaults for later).
final class PlayerPlatformProfile {
  const PlayerPlatformProfile._();

  /// Builds the [VideoControllerConfiguration] for the current OS.
  static VideoControllerConfiguration videoControllerConfig() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
      TargetPlatform.linux => const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
      _ => const VideoControllerConfiguration(),
    };
  }

  /// Applies cache, demuxer, hardware decoding, and frame-drop properties.
  static Future<void> configureNativePlayer(
    mk.NativePlayer player, {
    required bool isAndroidTv,
  }) async {
    // Allow local Freebox `ftp://` URLs through libmpv's playlist loader.
    await player.setProperty('load-unsafe-playlists', 'yes');

    // Generous RAM-only cache / readahead for smooth local FTP streaming (incl. 4K HEVC).
    await player.setProperty('cache', 'yes');
    await player.setProperty('cache-on-disk', 'no');
    await player.setProperty('demuxer-max-bytes', '134217728');
    await player.setProperty('demuxer-max-back-bytes', '33554432');
    await player.setProperty('demuxer-readahead-secs', '20');
    await player.setProperty('framedrop', 'vo');

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // Zero-copy MediaCodec avoids CPU<->GPU copies and stride artifacts on TV SoCs.
        await player.setProperty('hwdec', 'mediacodec');
        await player.setProperty('vd-lavc-dr', 'yes');
        if (isAndroidTv) {
          await player.setProperty('profile', 'fast');
        }
      case TargetPlatform.linux:
        await player.setProperty('hwdec', 'vaapi,auto');
        await player.setProperty('profile', 'fast');
      default:
        await player.setProperty('hwdec', 'auto-safe');
    }
  }

  /// Applies HDR / SDR tone-mapping properties adapted to the current OS.
  static Future<void> applyHdrMode(
    mk.NativePlayer player,
    HdrDisplayMode mode,
  ) async {
    switch (mode) {
      case HdrDisplayMode.auto:
        // Avoid forcing target-colorspace-hint on Android TV in Auto mode:
        // some TV GPUs render a purple tint / drop frames when SDR is hinted.
        if (defaultTargetPlatform == TargetPlatform.android) {
          await player.setProperty('tone-mapping', 'hable');
          await player.setProperty('target-colorspace-hint', 'no');
        } else {
          await player.setProperty('tone-mapping', 'auto');
          await player.setProperty('target-colorspace-hint', 'yes');
        }
      case HdrDisplayMode.forceSdr:
        await player.setProperty('tone-mapping', 'hable');
        await player.setProperty('target-colorspace-hint', 'no');
      case HdrDisplayMode.hdr:
        await player.setProperty('tone-mapping', 'clip');
        await player.setProperty('target-colorspace-hint', 'yes');
    }
  }
}
