import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/services/playback_preferences.dart';

/// Platform-tuned libmpv / [VideoController] configuration.
///
/// Separates Android / Android TV hardware-decoding & tone-mapping tuning from
/// Desktop (Linux / Windows / macOS) quality-oriented GPU scaling, dithering,
/// debanding, and HDR-to-SDR tone-mapping.
final class PlayerPlatformProfile {
  const PlayerPlatformProfile._();

  static bool _isDesktop(TargetPlatform platform) {
    return switch (platform) {
      TargetPlatform.linux ||
      TargetPlatform.windows ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  /// Whether playback should automatically pause on [state] for [platform].
  ///
  /// On Desktop (Linux/Windows/macOS), losing window focus (e.g. moving the
  /// cursor to another monitor on a tiling WM like Hyprland) emits
  /// [AppLifecycleState.inactive] and must not interrupt playback.
  /// On Mobile & Android TV, keep pausing on `inactive`, `paused`, and `hidden`.
  static bool shouldPauseOnLifecycleState(
    AppLifecycleState state, {
    TargetPlatform? platform,
  }) {
    final target = platform ?? defaultTargetPlatform;
    if (_isDesktop(target)) {
      return state == AppLifecycleState.paused;
    }
    return state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
  }

  /// Builds the [VideoControllerConfiguration] for the current OS.
  static VideoControllerConfiguration videoControllerConfig({
    TargetPlatform? platform,
  }) {
    return switch (platform ?? defaultTargetPlatform) {
      TargetPlatform.android => const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
      TargetPlatform.linux || TargetPlatform.windows || TargetPlatform.macOS =>
        const VideoControllerConfiguration(enableHardwareAcceleration: true),
      _ => const VideoControllerConfiguration(),
    };
  }

  /// Returns the ordered libmpv properties to apply for [platform].
  static Map<String, String> nativePlayerProperties({
    required bool isAndroidTv,
    TargetPlatform? platform,
  }) {
    final target = platform ?? defaultTargetPlatform;
    final properties = <String, String>{
      // Allow local Freebox `ftp://` URLs through libmpv's playlist loader.
      'load-unsafe-playlists': 'yes',
      // Fail fast on unreachable LAN / FTP sockets instead of OS ~2 min TCP SYN timeout.
      'network-timeout': '10',
      // Generous RAM-only cache / readahead for smooth local FTP streaming (incl. 4K HEVC).
      'cache': 'yes',
      'cache-on-disk': 'no',
      'demuxer-max-bytes': '134217728',
      'demuxer-max-back-bytes': '33554432',
      'demuxer-readahead-secs': '20',
      'framedrop': 'vo',
    };

    switch (target) {
      case TargetPlatform.android:
        // Zero-copy MediaCodec avoids CPU<->GPU copies and stride artifacts on TV SoCs.
        properties['hwdec'] = 'mediacodec';
        properties['vd-lavc-dr'] = 'yes';
        if (isAndroidTv) {
          properties['profile'] = 'fast';
        }
      case TargetPlatform.linux:
        properties['hwdec'] = 'vaapi,auto-safe';
      case TargetPlatform.windows:
        // Copy-back D3D11VA keeps GPU decoding while allowing full ANGLE/GL shaders.
        properties['hwdec'] = 'd3d11va-copy,auto-safe';
      default:
        properties['hwdec'] = 'auto-safe';
    }

    if (_isDesktop(target)) {
      properties.addAll(const {
        'scale': 'spline36',
        'cscale': 'spline36',
        'dscale': 'mitchell',
        'correct-downscaling': 'yes',
        'linear-downscaling': 'yes',
        'sigmoid-upscaling': 'yes',
        'dither-depth': 'auto',
        'deband': 'yes',
        'deband-iterations': '1',
        'deband-threshold': '35',
        'deband-range': '16',
      });
    }

    return properties;
  }

  /// Applies cache, demuxer, hardware decoding, scaling, and deband properties.
  static Future<void> configureNativePlayer(
    mk.NativePlayer player, {
    required bool isAndroidTv,
    TargetPlatform? platform,
  }) async {
    final properties = nativePlayerProperties(
      isAndroidTv: isAndroidTv,
      platform: platform,
    );
    for (final entry in properties.entries) {
      await player.setProperty(entry.key, entry.value);
    }
  }

  /// Returns the ordered libmpv HDR/SDR tone-mapping properties for [mode].
  static Map<String, String> hdrModeProperties(
    HdrDisplayMode mode, {
    TargetPlatform? platform,
  }) {
    final target = platform ?? defaultTargetPlatform;
    switch (mode) {
      case HdrDisplayMode.auto:
        if (target == TargetPlatform.android) {
          // Avoid forcing target-colorspace-hint on Android TV in Auto mode:
          // some TV GPUs render a purple tint / drop frames when SDR is hinted.
          return const {
            'tone-mapping': 'hable',
            'target-colorspace-hint': 'no',
          };
        }
        // media_kit_video renders into an 8-bit SDR Flutter texture on desktop:
        // disable HDR passthrough hints and tone-map cleanly to SDR with BT.2390.
        return const {
          'tone-mapping': 'bt.2390',
          'hdr-compute-peak': 'yes',
          'target-colorspace-hint': 'no',
        };
      case HdrDisplayMode.forceSdr:
        return const {
          'tone-mapping': 'hable',
          'hdr-compute-peak': 'yes',
          'target-colorspace-hint': 'no',
        };
      case HdrDisplayMode.hdr:
        return const {'tone-mapping': 'clip', 'target-colorspace-hint': 'yes'};
    }
  }

  /// Applies HDR / SDR tone-mapping properties adapted to the current OS.
  static Future<void> applyHdrMode(
    mk.NativePlayer player,
    HdrDisplayMode mode, {
    TargetPlatform? platform,
  }) async {
    final properties = hdrModeProperties(mode, platform: platform);
    for (final entry in properties.entries) {
      await player.setProperty(entry.key, entry.value);
    }
  }
}
