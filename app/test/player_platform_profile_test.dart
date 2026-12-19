import 'dart:ui' show AppLifecycleState;

import 'package:cinematex_app/data/services/playback_preferences.dart';
import 'package:cinematex_app/ui/features/player/view_models/player_platform_profile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlayerPlatformProfile.videoControllerConfig', () {
    test('enables hardware acceleration on desktop and android', () {
      for (final platform in const [
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.android,
      ]) {
        final config = PlayerPlatformProfile.videoControllerConfig(
          platform: platform,
        );
        expect(config.enableHardwareAcceleration, isTrue);
      }
    });
  });

  group('PlayerPlatformProfile.nativePlayerProperties', () {
    test(
      'configures Windows with d3d11va-copy and desktop quality shaders',
      () {
        final props = PlayerPlatformProfile.nativePlayerProperties(
          isAndroidTv: false,
          platform: TargetPlatform.windows,
        );

        expect(props['hwdec'], 'd3d11va-copy,auto-safe');
        expect(props['scale'], 'spline36');
        expect(props['cscale'], 'spline36');
        expect(props['dscale'], 'mitchell');
        expect(props['correct-downscaling'], 'yes');
        expect(props['linear-downscaling'], 'yes');
        expect(props['sigmoid-upscaling'], 'yes');
        expect(props['dither-depth'], 'auto');
        expect(props['deband'], 'yes');
        expect(props['deband-iterations'], '1');
        expect(props['deband-threshold'], '35');
        expect(props['deband-range'], '16');
        expect(props.containsKey('profile'), isFalse);
      },
    );

    test(
      'configures Linux with vaapi and quality shaders without fast profile',
      () {
        final props = PlayerPlatformProfile.nativePlayerProperties(
          isAndroidTv: false,
          platform: TargetPlatform.linux,
        );

        expect(props['hwdec'], 'vaapi,auto-safe');
        expect(props['network-timeout'], '10');
        expect(props['scale'], 'spline36');
        expect(props['dither-depth'], 'auto');
        expect(props['deband'], 'yes');
        expect(props.containsKey('profile'), isFalse);
      },
    );

    test(
      'keeps Android TV on mediacodec fast profile without desktop shaders',
      () {
        final props = PlayerPlatformProfile.nativePlayerProperties(
          isAndroidTv: true,
          platform: TargetPlatform.android,
        );

        expect(props['hwdec'], 'mediacodec');
        expect(props['vd-lavc-dr'], 'yes');
        expect(props['profile'], 'fast');
        expect(props.containsKey('deband'), isFalse);
        expect(props.containsKey('scale'), isFalse);
      },
    );
  });

  group('PlayerPlatformProfile.hdrModeProperties', () {
    test('tone-maps HDR to SDR on desktop in auto mode', () {
      for (final platform in const [
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ]) {
        final props = PlayerPlatformProfile.hdrModeProperties(
          HdrDisplayMode.auto,
          platform: platform,
        );

        expect(props['tone-mapping'], 'bt.2390');
        expect(props['hdr-compute-peak'], 'yes');
        expect(props['target-colorspace-hint'], 'no');
      }
    });

    test('keeps hable SDR tone-mapping on Android in auto mode', () {
      final props = PlayerPlatformProfile.hdrModeProperties(
        HdrDisplayMode.auto,
        platform: TargetPlatform.android,
      );

      expect(props['tone-mapping'], 'hable');
      expect(props['target-colorspace-hint'], 'no');
    });

    test('enables colorspace hint only in explicit HDR mode', () {
      final props = PlayerPlatformProfile.hdrModeProperties(
        HdrDisplayMode.hdr,
        platform: TargetPlatform.windows,
      );

      expect(props['tone-mapping'], 'clip');
      expect(props['target-colorspace-hint'], 'yes');
    });
  });

  group('PlayerPlatformProfile.shouldPauseOnLifecycleState', () {
    test('does not pause on inactive or hidden on desktop', () {
      for (final platform in const [
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      ]) {
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.inactive,
            platform: platform,
          ),
          isFalse,
        );
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.hidden,
            platform: platform,
          ),
          isFalse,
        );
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.paused,
            platform: platform,
          ),
          isTrue,
        );
      }
    });

    test('pauses on inactive, hidden and paused on Android / iOS', () {
      for (final platform in const [
        TargetPlatform.android,
        TargetPlatform.iOS,
      ]) {
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.inactive,
            platform: platform,
          ),
          isTrue,
        );
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.hidden,
            platform: platform,
          ),
          isTrue,
        );
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.paused,
            platform: platform,
          ),
          isTrue,
        );
        expect(
          PlayerPlatformProfile.shouldPauseOnLifecycleState(
            AppLifecycleState.resumed,
            platform: platform,
          ),
          isFalse,
        );
      }
    });
  });
}
