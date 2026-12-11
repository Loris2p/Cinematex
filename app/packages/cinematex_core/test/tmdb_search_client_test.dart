import 'dart:convert';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('TmdbSearchClient', () {
    test(
      'searchMovies calls /search/movie with Bearer token and parses results',
      () async {
        final client = TmdbSearchClient(
          readingToken: 'tmdb-bearer',
          httpClient: MockClient((request) async {
            expect(request.headers['Authorization'], 'Bearer tmdb-bearer');
            expect(request.url.path, '/3/search/movie');
            expect(request.url.queryParameters['query'], 'Inception');
            expect(request.url.queryParameters['language'], 'fr-FR');

            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 27205,
                    'title': 'Inception',
                    'overview': 'Un voleur...',
                    'poster_path': '/poster.jpg',
                    'release_date': '2010-07-16',
                  },
                ],
              }),
              200,
            );
          }),
        );

        final results = await client.searchMovies('Inception');
        expect(results, hasLength(1));
        expect(results.first.tmdbId, 27205);
        expect(results.first.type, MediaType.movie);
        expect(
          results.first.posterUrl,
          'https://image.tmdb.org/t/p/w500/poster.jpg',
        );
        expect(results.first.releaseYear, 2010);
      },
    );

    test(
      'searchSeries calls /search/tv and parses name/first_air_date',
      () async {
        final client = TmdbSearchClient(
          readingToken: 'tmdb-bearer',
          httpClient: MockClient((request) async {
            expect(request.url.path, '/3/search/tv');
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'id': 95396,
                    'name': 'Severance',
                    'overview': 'Lumon...',
                    'poster_path': null,
                    'first_air_date': '2022-02-18',
                  },
                ],
              }),
              200,
            );
          }),
        );

        final results = await client.searchSeries('Severance');
        expect(results, hasLength(1));
        expect(results.first.type, MediaType.series);
        expect(results.first.posterUrl, isNull);
        expect(results.first.releaseYear, 2022);
      },
    );

    test('returns empty list on blank query without HTTP call', () async {
      var called = false;
      final client = TmdbSearchClient(
        readingToken: 'tmdb-bearer',
        httpClient: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );

      expect(await client.searchMovies('   '), isEmpty);
      expect(called, isFalse);
    });

    test('throws TmdbException on HTTP error', () async {
      final client = TmdbSearchClient(
        readingToken: 'bad-token',
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({'status_message': 'Invalid API key'}),
            401,
          );
        }),
      );

      await expectLater(
        () => client.searchMovies('Dune'),
        throwsA(
          isA<TmdbException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });
  });
}
