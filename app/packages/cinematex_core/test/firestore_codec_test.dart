import 'package:cinematex_core/cinematex_core.dart';
import 'package:test/test.dart';

void main() {
  group('FirestoreCodec', () {
    test('roundtrips all supported Firestore wire types', () {
      final timestamp = DateTime.utc(2026, 12, 11, 19, 30, 0);
      final input = <String, Object?>{
        'str': 'hello',
        'intVal': 42,
        'doubleVal': 3.5,
        'boolVal': true,
        'nullVal': null,
        'ts': timestamp,
        'list': ['a', 1],
        'emptyList': <Object?>[],
        'nested': {'k': 'v'},
      };

      final encoded = FirestoreCodec.toFirestoreFields(input);
      expect(encoded['intVal'], {'integerValue': '42'});
      expect(encoded['str'], {'stringValue': 'hello'});
      expect(encoded['boolVal'], {'booleanValue': true});
      expect(encoded['nullVal'], {'nullValue': null});
      expect(encoded['emptyList'], {'arrayValue': <String, Object?>{}});

      final decoded = FirestoreCodec.fromFirestoreFields(encoded);
      expect(decoded['str'], 'hello');
      expect(decoded['intVal'], 42);
      expect(decoded['doubleVal'], 3.5);
      expect(decoded['boolVal'], isTrue);
      expect(decoded['nullVal'], isNull);
      expect(decoded['ts'], timestamp);
      expect(decoded['list'], ['a', 1]);
      expect(decoded['emptyList'], isEmpty);
      expect(decoded['nested'], {'k': 'v'});
    });

    test('decodes Profile, Media, Episode, Progress and MediaRequest', () {
      final profile = FirestoreCodec.profileFromFields(
        'prof_1',
        FirestoreCodec.toFirestoreFields({
          'name': 'Loris',
          'avatar_url': 'https://img/a.png',
          'is_kid': false,
          'preferred_audio_lang': 'fr',
          'preferred_subtitle_lang': 'none',
        }),
      );
      expect(profile.id, 'prof_1');
      expect(profile.name, 'Loris');
      expect(profile.preferredAudioLang, 'fr');

      final media = FirestoreCodec.mediaFromFields(
        'med_1',
        FirestoreCodec.toFirestoreFields({
          'type': 'movie',
          'title': 'Dune',
          'tmdb_id': 438631,
          'overview': 'Arrakis',
          'poster_url': 'https://img/p.jpg',
          'backdrop_url': 'https://img/b.jpg',
          'allowed_profiles': ['prof_1'],
          'file_path': '/Disque dur/Films/Dune.mkv',
        }),
      );
      expect(media.type, MediaType.movie);
      expect(media.tmdbId, 438631);
      expect(media.allowedProfiles, ['prof_1']);

      final ep = FirestoreCodec.episodeFromFields(
        'ep_1',
        FirestoreCodec.toFirestoreFields({
          'season': 1,
          'episode': 2,
          'title': 'Pilot 2',
          'file_path': '/Disque dur/Series/S01E02.mkv',
        }),
      );
      expect(ep.season, 1);
      expect(ep.episode, 2);

      final updatedAt = DateTime.utc(2026, 12, 11, 20, 0);
      final progress = Progress(
        id: 'prof_1_med_1',
        profileId: 'prof_1',
        mediaId: 'med_1',
        positionSec: 600,
        durationSec: 7200,
        completed: false,
        updatedAt: updatedAt,
      );
      final roundtrippedProgress = FirestoreCodec.progressFromFields(
        'prof_1_med_1',
        FirestoreCodec.progressToFields(progress),
      );
      expect(roundtrippedProgress, progress);

      final request = MediaRequest(
        id: 'req_1',
        profileId: 'prof_1',
        tmdbId: 123,
        type: MediaType.series,
        title: 'Severance',
        posterUrl: 'https://img/sev.jpg',
        status: RequestStatus.inProgress,
        progressPercent: 45,
        createdAt: updatedAt,
      );
      final roundtrippedRequest = FirestoreCodec.mediaRequestFromFields(
        'req_1',
        FirestoreCodec.mediaRequestToFields(request),
      );
      expect(roundtrippedRequest, request);
    });
  });
}
