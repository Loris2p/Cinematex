import 'package:cinematex_app/ui/core/platform/window_fullscreen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final desktopCalls = <String>[];
  final systemUiCalls = <MethodCall>[];

  setUp(() {
    desktopCalls.clear();
    systemUiCalls.clear();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, (call) async {
          desktopCalls.add(call.method);
          return null;
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          systemUiCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('WindowFullscreen.isDesktopPlatform', () {
    test('returns true for Linux, Windows, and macOS when not web', () {
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.linux,
          isWeb: false,
        ),
        isTrue,
      );
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.windows,
          isWeb: false,
        ),
        isTrue,
      );
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.macOS,
          isWeb: false,
        ),
        isTrue,
      );
    });

    test('returns false for mobile platforms and web', () {
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.android,
          isWeb: false,
        ),
        isFalse,
      );
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.iOS,
          isWeb: false,
        ),
        isFalse,
      );
      expect(
        WindowFullscreen.isDesktopPlatform(
          platform: TargetPlatform.linux,
          isWeb: true,
        ),
        isFalse,
      );
    });
  });

  group('WindowFullscreen.enter / exit', () {
    for (final platform in const [
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    ]) {
      test('uses media_kit_video native channel on $platform', () async {
        await WindowFullscreen.enter(platform: platform, isWeb: false);
        await WindowFullscreen.exit(platform: platform, isWeb: false);

        expect(desktopCalls, [
          'Utils.EnterNativeFullscreen',
          'Utils.ExitNativeFullscreen',
        ]);
        expect(systemUiCalls, isEmpty);
      });
    }

    for (final platform in const [TargetPlatform.android, TargetPlatform.iOS]) {
      test('uses SystemChrome UI modes on $platform', () async {
        await WindowFullscreen.enter(platform: platform, isWeb: false);
        await WindowFullscreen.exit(platform: platform, isWeb: false);

        expect(desktopCalls, isEmpty);
        expect(
          systemUiCalls.map((c) => '${c.method}:${c.arguments}').toList(),
          [
            'SystemChrome.setEnabledSystemUIMode:SystemUiMode.immersiveSticky',
            'SystemChrome.setEnabledSystemUIMode:SystemUiMode.edgeToEdge',
          ],
        );
      });
    }

    test('handles MissingPluginException gracefully on desktop', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(WindowFullscreen.channel, null);

      await expectLater(
        WindowFullscreen.enter(platform: TargetPlatform.linux, isWeb: false),
        completes,
      );
      await expectLater(
        WindowFullscreen.exit(platform: TargetPlatform.windows, isWeb: false),
        completes,
      );
    });
  });
}
