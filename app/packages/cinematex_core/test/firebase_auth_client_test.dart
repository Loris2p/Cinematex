import 'dart:convert';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('FirebaseAuthClient', () {
    test(
      'signInWithPassword stores refresh token and returns session',
      () async {
        final storage = MemoryTokenStorage();
        final now = DateTime.utc(2026, 12, 11, 18, 0, 0);

        final client = FirebaseAuthClient(
          webApiKey: 'test-api-key',
          tokenStorage: storage,
          clock: () => now,
          httpClient: MockClient((request) async {
            expect(request.method, 'POST');
            expect(request.url.host, 'identitytoolkit.googleapis.com');
            expect(request.url.path, '/v1/accounts:signInWithPassword');
            expect(request.url.queryParameters['key'], 'test-api-key');

            final body = jsonDecode(request.body) as Map<String, Object?>;
            expect(body['email'], 'famille@example.com');
            expect(body['password'], 'secret');
            expect(body['returnSecureToken'], isTrue);

            return http.Response(
              jsonEncode({
                'idToken': 'id-tok-1',
                'refreshToken': 'ref-tok-1',
                'expiresIn': '3600',
                'localId': 'uid-client',
                'email': 'famille@example.com',
              }),
              200,
            );
          }),
        );

        final session = await client.signInWithPassword(
          email: ' famille@example.com ',
          password: 'secret',
        );

        expect(session.idToken, 'id-tok-1');
        expect(session.refreshToken, 'ref-tok-1');
        expect(session.localId, 'uid-client');
        expect(session.expiresAt, now.add(const Duration(hours: 1)));
        expect(await storage.readRefreshToken(), 'ref-tok-1');
      },
    );

    test('getValidIdToken proactively refreshes when expiring soon', () async {
      var currentTime = DateTime.utc(2026, 12, 11, 18, 0, 0);
      var refreshCalls = 0;
      final storage = MemoryTokenStorage(initialRefreshToken: 'stored-ref');

      final client = FirebaseAuthClient(
        webApiKey: 'test-api-key',
        tokenStorage: storage,
        clock: () => currentTime,
        httpClient: MockClient((request) async {
          expect(request.url.host, 'securetoken.googleapis.com');
          expect(request.url.path, '/v1/token');
          refreshCalls++;
          return http.Response(
            jsonEncode({
              'id_token': 'id-tok-$refreshCalls',
              'refresh_token': 'ref-tok-$refreshCalls',
              'expires_in': '3600',
              'user_id': 'uid-client',
            }),
            200,
          );
        }),
      );

      // First call refreshes using stored refresh token
      final firstToken = await client.getValidIdToken();
      expect(firstToken, 'id-tok-1');
      expect(refreshCalls, 1);

      // 30 minutes later: cached token is still valid
      currentTime = currentTime.add(const Duration(minutes: 30));
      expect(await client.getValidIdToken(), 'id-tok-1');
      expect(refreshCalls, 1);

      // 59m10s after issue (within 60s leeway): triggers proactive refresh
      currentTime = currentTime.add(const Duration(minutes: 29, seconds: 10));
      expect(await client.getValidIdToken(), 'id-tok-2');
      expect(refreshCalls, 2);
      expect(await storage.readRefreshToken(), 'ref-tok-2');
    });

    test('throws AuthException with Firebase error code on 400', () async {
      final client = FirebaseAuthClient(
        webApiKey: 'test-api-key',
        tokenStorage: MemoryTokenStorage(),
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'error': {'code': 400, 'message': 'INVALID_LOGIN_CREDENTIALS'},
            }),
            400,
          );
        }),
      );

      await expectLater(
        () => client.signInWithPassword(email: 'a@b.c', password: 'wrong'),
        throwsA(
          isA<AuthException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INVALID_LOGIN_CREDENTIALS'),
        ),
      );
    });

    test(
      'restoreSession returns null when empty and signOut clears storage',
      () async {
        final storage = MemoryTokenStorage();
        final client = FirebaseAuthClient(
          webApiKey: 'test-api-key',
          tokenStorage: storage,
          httpClient: MockClient((_) async => http.Response('{}', 200)),
        );

        expect(await client.restoreSession(), isNull);

        await storage.saveRefreshToken('tok');
        await client.signOut();
        expect(await storage.readRefreshToken(), isNull);
        expect(client.currentSession, isNull);
      },
    );
  });
}
