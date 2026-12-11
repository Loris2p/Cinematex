import 'package:cinematex_core/cinematex_core.dart';
import 'package:test/test.dart';

void main() {
  group('MediaType & RequestStatus', () {
    test('roundtrips wire values', () {
      for (final type in MediaType.values) {
        expect(MediaType.fromWire(type.wireValue), type);
      }
      for (final status in RequestStatus.values) {
        expect(RequestStatus.fromWire(status.wireValue), status);
      }
    });

    test('throws FirestoreException on unknown values', () {
      expect(
        () => MediaType.fromWire('anime'),
        throwsA(isA<FirestoreException>()),
      );
      expect(
        () => RequestStatus.fromWire('downloading'),
        throwsA(isA<FirestoreException>()),
      );
    });
  });

  group('Domain models', () {
    test('Media checks allowedProfiles and enforces immutability', () {
      final source = ['p1', 'p2'];
      final media = Media(
        id: 'm1',
        type: MediaType.movie,
        title: 'Inception',
        tmdbId: 27205,
        overview: 'Dream heist',
        posterUrl: 'https://example.com/poster.jpg',
        backdropUrl: 'https://example.com/backdrop.jpg',
        allowedProfiles: source,
        filePath: '/Disque dur/Films/Inception.mkv',
      );
      source.add('p3');

      expect(media.isAllowedFor('p1'), isTrue);
      expect(media.isAllowedFor('p3'), isFalse);
      expect(() => media.allowedProfiles.add('p4'), throwsUnsupportedError);
    });

    test('Episode sorts by season then episode', () {
      const episodes = [
        Episode(season: 2, episode: 1, title: 'S2E1', filePath: '/a'),
        Episode(season: 1, episode: 3, title: 'S1E3', filePath: '/b'),
        Episode(season: 1, episode: 1, title: 'S1E1', filePath: '/c'),
      ];
      final sorted = [...episodes]..sort();
      expect(sorted.map((e) => e.title), ['S1E1', 'S1E3', 'S2E1']);
    });

    test('Progress builds deterministic document IDs and clamps ratio', () {
      expect(
        Progress.documentId(profileId: 'alice', mediaId: 'movie1'),
        'alice_movie1',
      );
      expect(
        Progress.documentId(
          profileId: 'alice',
          mediaId: 'series1',
          episodeId: 'ep01',
        ),
        'alice_ep01',
      );

      final progress = Progress(
        profileId: 'alice',
        mediaId: 'movie1',
        positionSec: 1200,
        durationSec: 2400,
        completed: false,
        updatedAt: DateTime.utc(2026, 12, 11, 18, 0),
      );
      expect(progress.ratio, closeTo(0.5, 0.0001));
      expect(progress.copyWith(durationSec: 0).ratio, 0);
      expect(progress.copyWith(positionSec: 3000).ratio, 1);
    });
  });
}
