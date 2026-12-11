import 'package:cinematex_core/cinematex_core.dart';
import 'package:test/test.dart';

void main() {
  group('FtpUrlBuilder', () {
    test(
      'encodes spaces, UTF-8 accents and special characters per segment',
      () {
        const builder = FtpUrlBuilder();
        final url = builder.buildUrl(
          '/Disque dur/Films/Été 2026 [1080p] #1 (100%).mkv',
        );
        expect(
          url,
          'ftp://mafreebox.freebox.fr/Disque%20dur/Films/%C3%89t%C3%A9%202026%20%5B1080p%5D%20%231%20(100%25).mkv',
        );
      },
    );

    test('supports custom host, non-default port and path prefix', () {
      const builder = FtpUrlBuilder(
        config: FtpConfig(
          host: '192.168.1.254',
          port: 2121,
          pathPrefix: '/Freebox',
        ),
      );
      expect(
        builder.buildUrl('/Films/Inception.mkv'),
        'ftp://192.168.1.254:2121/Freebox/Films/Inception.mkv',
      );
    });

    test('returns already-formed ftp or http URLs unchanged', () {
      const builder = FtpUrlBuilder();
      const existing = 'ftp://mafreebox.freebox.fr/Disque%20dur/movie.mkv';
      expect(builder.buildUrl(existing), existing);
    });

    test('throws ArgumentError on empty path', () {
      const builder = FtpUrlBuilder();
      expect(() => builder.buildUrl('   '), throwsArgumentError);
    });
  });
}
