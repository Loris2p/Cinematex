import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Controls OS-level fullscreen across Desktop (Linux/Windows/macOS) and Mobile.
///
/// On desktop targets, delegates to `media_kit_video`'s native GTK/Win32/AppKit
/// window fullscreen channel (already registered by the plugin).
/// On mobile targets, toggles Android/iOS system UI overlays via [SystemChrome].
abstract final class WindowFullscreen {
  /// Native method channel registered by `media_kit_video`.
  static const MethodChannel channel = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );

  /// Returns whether [platform] (defaulting to [defaultTargetPlatform]) is a
  /// native desktop target supporting window-level fullscreen.
  static bool isDesktopPlatform({
    TargetPlatform? platform,
    bool isWeb = kIsWeb,
  }) {
    if (isWeb) return false;
    return switch (platform ?? defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.windows ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  /// Enters fullscreen mode for the current platform.
  static Future<void> enter({
    TargetPlatform? platform,
    bool isWeb = kIsWeb,
  }) async {
    if (isDesktopPlatform(platform: platform, isWeb: isWeb)) {
      await _invokeDesktopMethod('Utils.EnterNativeFullscreen');
      return;
    }
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  /// Exits fullscreen mode for the current platform.
  static Future<void> exit({
    TargetPlatform? platform,
    bool isWeb = kIsWeb,
  }) async {
    if (isDesktopPlatform(platform: platform, isWeb: isWeb)) {
      await _invokeDesktopMethod('Utils.ExitNativeFullscreen');
      return;
    }
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  static Future<void> _invokeDesktopMethod(String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } on MissingPluginException {
      // No-op in headless/unit test environments without native plugin bindings.
    } on PlatformException catch (error) {
      debugPrint('WindowFullscreen.$method failed: $error');
    }
  }
}
