import 'dart:convert';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

FirebaseAuthClient _makeReadyAuthClient() {
  final now = DateTime.utc(2026, 12, 11, 18, 0);
  return FirebaseAuthClient(
    webApiKey: 'key',
    tokenStorage: MemoryTokenStorage(initialRefreshToken: 'ref'),
    clock: () => now,
    httpClient: MockClient((_) async {
      return http.Response(
        jsonEncode({
          'id_token': 'valid-jwt',
          'refresh_token': 'ref',
          'expires_in': '3600',
        }),
        200,
      );
    }),
  );
}

void main() {
  group('FirestoreClient', () {
    test(
      'listDocuments paginates with pageSize=300 and nextPageToken',
      () async {
        final calls = <Uri>[];
        final client = FirestoreClient(
          projectId: 'cinematex-test',
          authClient: _makeReadyAuthClient(),
          httpClient: MockClient((request) async {
            expect(request.headers['Authorization'], 'Bearer valid-jwt');
            calls.add(request.url);
            final pageToken = request.url.queryParameters['pageToken'];
            expect(request.url.queryParameters['pageSize'], '300');

            if (pageToken == null) {
              return http.Response(
                jsonEncode({
                  'documents': [
                    {
                      'name': 'projects/cinematex-test/databases/(default)/documents/profiles/p1',
                      'fields': FirestoreCodec.toFirestoreFields({
                        'name': 'Alice',
                        'avatar_url': '',
                        'is_kid': false,
                      }),
                    },
                  ],
                  'nextPageToken': 'page-2',
                }),
                200,
              );
            }

            expect(pageToken, 'page-2');
            return http.Response(
              jsonEncode({
                'documents': [
                  {
                    'name': 'projects/cinematex-test/databases/(default)/documents/profiles/p2',
                    'fields': FirestoreCodec.toFirestoreFields({
                      'name': 'Bob',
                      'avatar_url': '',
                      'is_kid': true,
                    }),
                  },
                ],
              }),
              200,
            );
          }),
        );

        final profiles = await client.listProfiles();
        expect(calls.length, 2);
        expect(profiles.map((p) => p.name), ['Alice', 'Bob']);
        expect(profiles.last.isKid, isTrue);
      },
    );

    test(
      'getDocument returns null on 404 and filters media by profile',
      () async {
        final client = FirestoreClient(
          projectId: 'cinematex-test',
          authClient: _makeReadyAuthClient(),
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/media/missing')) {
              return http.Response('{"error":{"message":"NOT_FOUND"}}', 404);
            }
            return http.Response(
              jsonEncode({
                'documents': [
                  {
                    'name': 'projects/cinematex-test/databases/(default)/documents/media/m1',
                    'fields': FirestoreCodec.toFirestoreFields({
                      'type': 'movie',
                      'title': 'Allowed',
                      'overview': '',
                      'poster_url': '',
                      'backdrop_url': '',
                      'allowed_profiles': ['p1'],
                      'file_path': '/Disque dur/Films/a.mkv',
                    }),
                  },
                  {
                    'name': 'projects/cinematex-test/databases/(default)/documents/media/m2',
                    'fields': FirestoreCodec.toFirestoreFields({
                      'type': 'movie',
                      'title': 'Hidden',
                      'overview': '',
                      'poster_url': '',
                      'backdrop_url': '',
                      'allowed_profiles': ['p2'],
                      'file_path': '/Disque dur/Films/b.mkv',
                    }),
                  },
                ],
              }),
              200,
            );
          }),
        );

        expect(await client.getMedia('missing'), isNull);
        final visible = await client.listMedia(allowedForProfileId: 'p1');
        expect(visible.map((m) => m.title), ['Allowed']);
      },
    );

    test(
      'saveProgress upserts via PATCH and createRequest posts to requests',
      () async {
        final updatedAt = DateTime.utc(2026, 12, 11, 21, 0);
        final client = FirestoreClient(
          projectId: 'cinematex-test',
          authClient: _makeReadyAuthClient(),
          httpClient: MockClient((request) async {
            if (request.method == 'PATCH' &&
                request.url.path.endsWith('/progress/p1_m1')) {
              final payload = jsonDecode(request.body) as Map<String, Object?>;
              return http.Response(
                jsonEncode({
                  'name': 'projects/cinematex-test/databases/(default)/documents/progress/p1_m1',
                  'fields': payload['fields'],
                }),
                200,
              );
            }
            if (request.method == 'POST' &&
                request.url.path.endsWith('/requests')) {
              final payload = jsonDecode(request.body) as Map<String, Object?>;
              return http.Response(
                jsonEncode({
                  'name': 'projects/cinematex-test/databases/(default)/documents/requests/req_auto',
                  'fields': payload['fields'],
                }),
                200,
              );
            }
            return http.Response('{"error":{"message":"Forbidden"}}', 403);
          }),
        );

        final saved = await client.saveProgress(
          Progress(
            profileId: 'p1',
            mediaId: 'm1',
            positionSec: 120,
            durationSec: 3600,
            completed: false,
            updatedAt: updatedAt,
          ),
        );
        expect(saved.id, 'p1_m1');
        expect(saved.positionSec, 120);

        final created = await client.createRequest(
          MediaRequest(
            profileId: 'p1',
            type: MediaType.movie,
            title: 'Interstellar',
            status: RequestStatus.pending,
            createdAt: updatedAt,
          ),
        );
        expect(created.id, 'req_auto');
        expect(created.title, 'Interstellar');
      },
    );
  });
}
