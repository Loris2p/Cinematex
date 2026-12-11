import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/firebase_auth_client.dart';
import '../errors.dart';
import '../models/models.dart';
import 'firestore_codec.dart';

/// Raw Firestore REST v1 document wrapper.
final class FirestoreDocument {
  const FirestoreDocument({
    required this.id,
    required this.name,
    required this.fields,
  });

  /// Extracted document ID (last path segment of [name]).
  final String id;

  /// Full Firestore document resource name.
  final String name;

  /// Raw Firestore REST `fields` map.
  final Map<String, Object?> fields;

  factory FirestoreDocument.fromJson(Map<String, Object?> json) {
    final name = json['name'];
    if (name is! String || name.isEmpty) {
      throw const FirestoreException('Firestore document is missing "name"');
    }
    final rawFields = json['fields'];
    final fields = rawFields is Map<String, Object?>
        ? rawFields
        : const <String, Object?>{};
    return FirestoreDocument(
      id: FirestoreCodec.extractDocumentId(name),
      name: name,
      fields: fields,
    );
  }
}

/// Cloud Firestore REST v1 client for Cinematex reader apps.
///
/// Strictly respects `firestore.rules` for the Client/Family account:
/// - Read-only on `profiles`, `media`, `media/{id}/episodes`
/// - Read/write on `progress`
/// - Read/create on `requests`
final class FirestoreClient {
  FirestoreClient({
    required this._projectId,
    required this._authClient,
    required this._httpClient,
    this._timeout = const Duration(seconds: 15),
    Uri? baseUri,
  }) : _baseUri = baseUri ?? Uri.parse('https://firestore.googleapis.com');

  /// Default page size used for Firestore `GET /documents/{collection}`.
  static const int defaultPageSize = 300;

  final String _projectId;
  final FirebaseAuthClient _authClient;
  final http.Client _httpClient;
  final Duration _timeout;
  final Uri _baseUri;

  String get _documentsPrefix =>
      '/v1/projects/$_projectId/databases/(default)/documents';

  /// Lists all documents in [collectionPath], automatically paginating with
  /// `pageSize` (default `300`) and `nextPageToken` until exhausted.
  Future<List<FirestoreDocument>> listDocuments(
    String collectionPath, {
    int pageSize = defaultPageSize,
  }) async {
    final cleanPath = _trimSlashes(collectionPath);
    final results = <FirestoreDocument>[];
    String? nextPageToken;

    do {
      final queryParams = <String, String>{
        'pageSize': pageSize.toString(),
        if (nextPageToken != null && nextPageToken.isNotEmpty)
          'pageToken': nextPageToken,
      };
      final uri = _baseUri.replace(
        path: '$_documentsPrefix/$cleanPath',
        queryParameters: queryParams,
      );

      final decoded = await _sendJson('GET', uri);
      final rawDocs = decoded['documents'];
      if (rawDocs is List<Object?>) {
        for (final item in rawDocs) {
          if (item is Map<String, Object?>) {
            results.add(FirestoreDocument.fromJson(item));
          }
        }
      }
      final token = decoded['nextPageToken'];
      nextPageToken = token is String && token.isNotEmpty ? token : null;
    } while (nextPageToken != null);

    return results;
  }

  /// Fetches a single document by relative [documentPath], or returns `null`
  /// when Firestore replies with HTTP 404.
  Future<FirestoreDocument?> getDocument(String documentPath) async {
    final cleanPath = _trimSlashes(documentPath);
    final uri = _baseUri.replace(path: '$_documentsPrefix/$cleanPath');

    final token = await _authClient.getValidIdToken();
    final response = await _executeRequest('GET', uri, token: token);

    if (response.statusCode == 404) {
      return null;
    }
    final decoded = _handleResponse(response);
    return FirestoreDocument.fromJson(decoded);
  }

  /// Creates a document with an auto-generated ID via `POST`.
  Future<FirestoreDocument> createDocument(
    String collectionPath,
    Map<String, Object?> fields,
  ) async {
    final cleanPath = _trimSlashes(collectionPath);
    final uri = _baseUri.replace(path: '$_documentsPrefix/$cleanPath');
    final decoded = await _sendJson('POST', uri, body: {'fields': fields});
    return FirestoreDocument.fromJson(decoded);
  }

  /// Creates or replaces a document at [documentPath] via `PATCH` (no mask).
  Future<FirestoreDocument> upsertDocument(
    String documentPath,
    Map<String, Object?> fields,
  ) async {
    final cleanPath = _trimSlashes(documentPath);
    final uri = _baseUri.replace(path: '$_documentsPrefix/$cleanPath');
    final decoded = await _sendJson('PATCH', uri, body: {'fields': fields});
    return FirestoreDocument.fromJson(decoded);
  }

  /// Partially updates only [fieldPaths] on [documentPath] via `PATCH`.
  Future<FirestoreDocument> patchFields(
    String documentPath,
    Map<String, Object?> fields,
    List<String> fieldPaths,
  ) async {
    final cleanPath = _trimSlashes(documentPath);
    final query = fieldPaths
        .map(
          (field) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(field)}',
        )
        .join('&');
    final uri = _baseUri.replace(
      path: '$_documentsPrefix/$cleanPath',
      query: query.isEmpty ? null : query,
    );
    final decoded = await _sendJson('PATCH', uri, body: {'fields': fields});
    return FirestoreDocument.fromJson(decoded);
  }

  // ---------------------------------------------------------------------------
  // Domain helpers
  // ---------------------------------------------------------------------------

  /// Lists all viewer profiles from `profiles`.
  Future<List<Profile>> listProfiles() async {
    final docs = await listDocuments('profiles');
    return docs
        .map((doc) => FirestoreCodec.profileFromFields(doc.id, doc.fields))
        .toList(growable: false);
  }

  /// Lists media documents, optionally filtered to those visible to [profileId].
  Future<List<Media>> listMedia({String? allowedForProfileId}) async {
    final docs = await listDocuments('media');
    final items = docs.map(
      (doc) => FirestoreCodec.mediaFromFields(doc.id, doc.fields),
    );
    if (allowedForProfileId == null) {
      return items.toList(growable: false);
    }
    return items
        .where((media) => media.isAllowedFor(allowedForProfileId))
        .toList(growable: false);
  }

  /// Fetches a single [Media] by ID, or `null` if not found.
  Future<Media?> getMedia(String mediaId) async {
    final doc = await getDocument('media/$mediaId');
    if (doc == null) return null;
    return FirestoreCodec.mediaFromFields(doc.id, doc.fields);
  }

  /// Lists episodes of a series sorted by `(season, episode)`.
  Future<List<Episode>> listEpisodes(String mediaId) async {
    final docs = await listDocuments('media/$mediaId/episodes');
    final episodes = docs
        .map((doc) => FirestoreCodec.episodeFromFields(doc.id, doc.fields))
        .toList();
    episodes.sort();
    return List<Episode>.unmodifiable(episodes);
  }

  /// Lists playback progress entries, optionally filtered by [profileId] and
  /// sorted by `updatedAt` descending.
  Future<List<Progress>> listProgress({String? profileId}) async {
    final docs = await listDocuments('progress');
    final entries = docs
        .map((doc) => FirestoreCodec.progressFromFields(doc.id, doc.fields))
        .where((entry) => profileId == null || entry.profileId == profileId)
        .toList();
    entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<Progress>.unmodifiable(entries);
  }

  /// Fetches the progress document for a movie or episode, if it exists.
  Future<Progress?> getProgress({
    required String profileId,
    required String mediaId,
    String? episodeId,
  }) async {
    final docId = Progress.documentId(
      profileId: profileId,
      mediaId: mediaId,
      episodeId: episodeId,
    );
    final doc = await getDocument('progress/$docId');
    if (doc == null) return null;
    return FirestoreCodec.progressFromFields(doc.id, doc.fields);
  }

  /// Saves (upserts) a [Progress] document using its deterministic ID.
  Future<Progress> saveProgress(Progress progress) async {
    final docId =
        progress.id ??
        Progress.documentId(
          profileId: progress.profileId,
          mediaId: progress.mediaId,
          episodeId: progress.episodeId,
        );
    final doc = await upsertDocument(
      'progress/$docId',
      FirestoreCodec.progressToFields(progress),
    );
    return FirestoreCodec.progressFromFields(doc.id, doc.fields);
  }

  /// Lists programme requests, optionally filtered by [profileId] and sorted
  /// newest first.
  Future<List<MediaRequest>> listRequests({String? profileId}) async {
    final docs = await listDocuments('requests');
    final requests = docs
        .map((doc) => FirestoreCodec.mediaRequestFromFields(doc.id, doc.fields))
        .where((req) => profileId == null || req.profileId == profileId)
        .toList();
    requests.sort((a, b) {
      final aTime = a.createdAt;
      final bTime = b.createdAt;
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return bTime.compareTo(aTime);
    });
    return List<MediaRequest>.unmodifiable(requests);
  }

  /// Creates a new programme request in `requests`.
  Future<MediaRequest> createRequest(MediaRequest request) async {
    final doc = await createDocument(
      'requests',
      FirestoreCodec.mediaRequestToFields(request),
    );
    return FirestoreCodec.mediaRequestFromFields(doc.id, doc.fields);
  }

  // ---------------------------------------------------------------------------
  // HTTP internals
  // ---------------------------------------------------------------------------

  Future<Map<String, Object?>> _sendJson(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
  }) async {
    final token = await _authClient.getValidIdToken();
    final response = await _executeRequest(
      method,
      uri,
      token: token,
      body: body,
    );
    return _handleResponse(response);
  }

  Future<http.Response> _executeRequest(
    String method,
    Uri uri, {
    required String token,
    Map<String, Object?>? body,
  }) async {
    final request = http.Request(method, uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    try {
      final streamed = await _httpClient.send(request).timeout(_timeout);
      return await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException catch (e) {
      throw NetworkException(
        'Firestore request timed out ($method $uri)',
        cause: e,
      );
    } on Object catch (e) {
      throw NetworkException(
        'Firestore request failed ($method $uri)',
        cause: e,
      );
    }
  }

  static Map<String, Object?> _handleResponse(http.Response response) {
    final decoded = _tryDecodeMap(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errorObj = decoded?['error'];
      final message = errorObj is Map<String, Object?>
          ? errorObj['message'] as String?
          : null;
      throw FirestoreException(
        message ?? 'Firestore request failed (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    return decoded ?? const <String, Object?>{};
  }

  static Map<String, Object?>? _tryDecodeMap(String body) {
    if (body.isEmpty) return null;
    try {
      final parsed = jsonDecode(body);
      return parsed is Map<String, Object?> ? parsed : null;
    } on FormatException {
      return null;
    }
  }

  static String _trimSlashes(String value) {
    return value.replaceAll(RegExp(r'^/+|/+$'), '');
  }
}
