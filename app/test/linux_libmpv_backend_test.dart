import 'package:cinematex_app/data/services/playback_preferences.dart';
import 'package:cinematex_app/ui/features/player/backends/linux_libmpv_backend.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LinuxLibmpvBackend', () {
    const channel = MethodChannel('test.cinematex.app/linux_mpv_player');
    late List<MethodCall> calls;
    var nextId = 100;

    setUp(() {
      calls = <MethodCall>[];
      nextId = 100;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'create') {
              return nextId++;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('creates player once and forwards playback commands', () async {
      final backend = LinuxLibmpvBackend(channel: channel);
      await backend.applyHdrMode(HdrDisplayMode.auto);
      await backend.open(
        'ftp://mafreebox.freebox.fr/Films/test.mkv',
        startPositionSec: 42,
      );
      await backend.playOrPause();
      await backend.seek(const Duration(seconds: 90));
      await backend.setVolume(80);
      await backend.setAudioTrack('2');
      await backend.setSubtitleTrack('1');
      await backend.pause();
      await backend.dispose();

      expect(calls.map((c) => c.method).toList(), [
        'create',
        'applyHdrMode',
        'open',
        'playOrPause',
        'seek',
        'setVolume',
        'setAudioTrack',
        'setSubtitleTrack',
        'pause',
        'dispose',
      ]);
      expect(calls[2].arguments, {
        'textureId': 100,
        'uri': 'ffmpeg://ftp://mafreebox.freebox.fr/Films/test.mkv',
        'startPositionSec': 42,
      });
    });

    test('streams state, tracks, and errors from native callbacks', () async {
      final backend = LinuxLibmpvBackend(channel: channel);
      await backend.open('ftp://mafreebox.freebox.fr/Films/test.mkv');

      Duration? lastPos;
      bool? lastPlaying;
      String? lastError;
      final subPos = backend.positionStream.listen((v) => lastPos = v);
      final subPlaying = backend.playingStream.listen((v) => lastPlaying = v);
      final subErr = backend.errorStream.listen((v) => lastError = v);

      backend.handleNativeCall(
        const MethodCall('onState', <String, Object>{
          'textureId': 100,
          'positionMs': 12500,
          'durationMs': 60000,
          'playing': true,
          'buffering': false,
          'completed': false,
          'volume': 100.0,
        }),
      );
      backend.handleNativeCall(
        const MethodCall('onError', <String, Object>{
          'textureId': 100,
          'message': 'ftp: FTP open failed',
        }),
      );
      await Future<void>.delayed(Duration.zero);

      expect(lastPos, const Duration(milliseconds: 12500));
      expect(lastPlaying, isTrue);
      expect(lastError, 'ftp: FTP open failed');

      await subPos.cancel();
      await subPlaying.cancel();
      await subErr.cancel();
      await backend.dispose();
    });

    testWidgets('updates AspectRatio on onResize', (tester) async {
      final backend = LinuxLibmpvBackend(channel: channel);
      await tester.runAsync(
        () => backend.open('ftp://mafreebox.freebox.fr/Films/test.mkv'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) =>
                SizedBox.expand(child: backend.buildView(context)),
          ),
        ),
      );

      expect(find.byType(Texture), findsOneWidget);
      expect(find.byType(AspectRatio), findsNothing);

      backend.handleNativeCall(
        const MethodCall('onResize', <String, Object>{
          'textureId': 100,
          'width': 1920,
          'height': 1080,
        }),
      );
      await tester.pump();

      final aspect = tester.widget<AspectRatio>(find.byType(AspectRatio));
      expect(aspect.aspectRatio, closeTo(16 / 9, 0.001));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(backend.dispose);
    });
  });
}
