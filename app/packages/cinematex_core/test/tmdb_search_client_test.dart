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

    test(
      'fetchDetails parses movie metadata and selects preferred raster logo',
      () async {
        final client = TmdbSearchClient(
          readingToken: 'tmdb-bearer',
          httpClient: MockClient((request) async {
            expect(request.url.path, '/3/movie/27205');
            expect(request.url.queryParameters['language'], 'fr-FR');
            expect(request.url.queryParameters['append_to_response'], 'images');
            expect(
              request.url.queryParameters['include_image_language'],
              'fr,en,null',
            );

            return http.Response(
              jsonEncode({
                'id': 27205,
                'release_date': '2010-07-16',
                'vote_average': 8.37,
                'runtime': 148,
                'genres': [
                  {'id': 878, 'name': 'Science-Fiction'},
                  {'id': 53, 'name': 'Thriller'},
                ],
                'images': {
                  'logos': [
                    {'iso_639_1': 'fr', 'file_path': '/logo_fr.svg'},
                    {'iso_639_1': 'en', 'file_path': '/logo_en.png'},
                    {'iso_639_1': 'fr', 'file_path': '/logo_fr.png'},
                  ],
                },
              }),
              200,
            );
          }),
        );

        final details = await client.fetchDetails(
          tmdbId: 27205,
          type: MediaType.movie,
        );
        expect(details, isNotNull);
        expect(details!.releaseYear, 2010);
        expect(details.voteAverage, closeTo(8.37, 0.001));
        expect(details.runtimeMinutes, 148);
        expect(details.numberOfSeasons, isNull);
        expect(details.genres, ['Science-Fiction', 'Thriller']);
        expect(details.logoUrl, 'https://image.tmdb.org/t/p/w500/logo_fr.png');
      },
    );

    test(
      'fetchDetails parses series seasons and falls back to en logo',
      () async {
        final client = TmdbSearchClient(
          readingToken: 'tmdb-bearer',
          httpClient: MockClient((request) async {
            expect(request.url.path, '/3/tv/95396');
            return http.Response(
              jsonEncode({
                'id': 95396,
                'first_air_date': '2022-02-18',
                'vote_average': 8.4,
                'number_of_seasons': 2,
                'genres': [
                  {'id': 18, 'name': 'Drame'},
                ],
                'images': {
                  'logos': [
                    {'iso_639_1': 'en', 'file_path': '/severance_en.png'},
                  ],
                },
              }),
              200,
            );
          }),
        );

        final details = await client.fetchDetails(
          tmdbId: 95396,
          type: MediaType.series,
        );
        expect(details, isNotNull);
        expect(details!.releaseYear, 2022);
        expect(details.numberOfSeasons, 2);
        expect(details.runtimeMinutes, isNull);
        expect(
          details.logoUrl,
          'https://image.tmdb.org/t/p/w500/severance_en.png',
        );
      },
    );

    test(
      'fetchDetails returns null without HTTP call when token is empty',
      () async {
        var called = false;
        final client = TmdbSearchClient(
          readingToken: '',
          httpClient: MockClient((_) async {
            called = true;
            return http.Response('{}', 200);
          }),
        );

        final details = await client.fetchDetails(
          tmdbId: 27205,
          type: MediaType.movie,
        );
        expect(details, isNull);
        expect(called, isFalse);
      },
    );
  });
}
