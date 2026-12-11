import '../errors.dart';
import '../models/models.dart';

/// Bidirectional codec between Dart values/models and Firestore REST v1 `fields`.
final class FirestoreCodec {
  const FirestoreCodec._();

  /// Extracts the document ID from a full Firestore resource `name`
  /// (`projects/{project}/databases/(default)/documents/.../{id}`).
  static String extractDocumentId(String documentName) {
    final segments = documentName.split('/');
    if (segments.isEmpty || segments.last.isEmpty) {
      throw FirestoreException(
        'Invalid Firestore document name: $documentName',
      );
    }
    return segments.last;
  }

  /// Encodes a plain Dart map into Firestore REST v1 `fields`.
  static Map<String, Object?> toFirestoreFields(Map<String, Object?> data) {
    final result = <String, Object?>{};
    for (final entry in data.entries) {
      result[entry.key] = encodeValue(entry.value);
    }
    return result;
  }

  /// Decodes Firestore REST v1 `fields` into a plain Dart map.
  static Map<String, Object?> fromFirestoreFields(
    Map<String, Object?>? fields,
  ) {
    if (fields == null || fields.isEmpty) {
      return const <String, Object?>{};
    }
    final result = <String, Object?>{};
    for (final entry in fields.entries) {
      final raw = entry.value;
      if (raw is! Map<String, Object?>) {
        throw FirestoreException(
          'Expected FirestoreValue map for field "${entry.key}"',
        );
      }
      result[entry.key] = decodeValue(raw);
    }
    return result;
  }

  /// Encodes a single Dart value into a Firestore REST `Value` JSON object.
  static Map<String, Object?> encodeValue(Object? value) {
    if (value == null) {
      return const {'nullValue': null};
    }
    if (value is String) {
      return {'stringValue': value};
    }
    if (value is bool) {
      return {'booleanValue': value};
    }
    if (value is int) {
      return {'integerValue': value.toString()};
    }
    if (value is double) {
      return {'doubleValue': value};
    }
    if (value is DateTime) {
      return {'timestampValue': value.toUtc().toIso8601String()};
    }
    if (value is List<Object?>) {
      return {
        'arrayValue': {
          if (value.isNotEmpty)
            'values': value.map(encodeValue).toList(growable: false),
        },
      };
    }
    if (value is Map<String, Object?>) {
      return {
        'mapValue': {'fields': toFirestoreFields(value)},
      };
    }
    throw FirestoreException(
      'Unsupported value type for Firestore encoding: ${value.runtimeType}',
    );
  }

  /// Decodes a single Firestore REST `Value` JSON object into a Dart value.
  static Object? decodeValue(Map<String, Object?> value) {
    if (value.containsKey('nullValue')) {
      return null;
    }
    if (value.containsKey('stringValue')) {
      return value['stringValue'] as String;
    }
    if (value.containsKey('booleanValue')) {
      return value['booleanValue'] as bool;
    }
    if (value.containsKey('integerValue')) {
      final raw = value['integerValue'];
      if (raw is int) return raw;
      if (raw is String) {
        final parsed = int.tryParse(raw);
        if (parsed != null) return parsed;
      }
      throw FirestoreException('Invalid integerValue: $raw');
    }
    if (value.containsKey('doubleValue')) {
      final raw = value['doubleValue'];
      if (raw is num) return raw.toDouble();
      if (raw is String) {
        final parsed = double.tryParse(raw);
        if (parsed != null) return parsed;
      }
      throw FirestoreException('Invalid doubleValue: $raw');
    }
    if (value.containsKey('timestampValue')) {
      final raw = value['timestampValue'];
      if (raw is String) {
        return DateTime.parse(raw).toUtc();
      }
      throw FirestoreException('Invalid timestampValue: $raw');
    }
    if (value.containsKey('arrayValue')) {
      final arrayObj = value['arrayValue'];
      if (arrayObj is! Map<String, Object?>) {
        return const <Object?>[];
      }
      final values = arrayObj['values'];
      if (values is! List<Object?>) {
        return const <Object?>[];
      }
      return values
          .map((item) {
            if (item is! Map<String, Object?>) {
              throw const FirestoreException('Invalid arrayValue element');
            }
            return decodeValue(item);
          })
          .toList(growable: false);
    }
    if (value.containsKey('mapValue')) {
      final mapObj = value['mapValue'];
      if (mapObj is! Map<String, Object?>) {
        return const <String, Object?>{};
      }
      final nested = mapObj['fields'];
      return fromFirestoreFields(
        nested is Map<String, Object?> ? nested : null,
      );
    }
    throw FirestoreException('Unsupported Firestore value: $value');
  }

  /// Decodes a [Profile] from a Firestore document ID and raw `fields`.
  static Profile profileFromFields(String id, Map<String, Object?> fields) {
    final map = fromFirestoreFields(fields);
    return Profile(
      id: id,
      name: _requireString(map, 'name'),
      avatarUrl: _optionalString(map, 'avatar_url') ?? '',
      isKid: _optionalBool(map, 'is_kid') ?? false,
      preferredAudioLang: _optionalString(map, 'preferred_audio_lang'),
      preferredSubtitleLang: _optionalString(map, 'preferred_subtitle_lang'),
    );
  }

  /// Decodes a [Media] from a Firestore document ID and raw `fields`.
  static Media mediaFromFields(String id, Map<String, Object?> fields) {
    final map = fromFirestoreFields(fields);
    final rawAllowed = map['allowed_profiles'];
    final allowedProfiles = rawAllowed is List<Object?>
        ? rawAllowed.whereType<String>().toList(growable: false)
        : const <String>[];

    return Media(
      id: id,
      type: MediaType.fromWire(_requireString(map, 'type')),
      title: _requireString(map, 'title'),
      tmdbId: _optionalInt(map, 'tmdb_id'),
      overview: _optionalString(map, 'overview') ?? '',
      posterUrl: _optionalString(map, 'poster_url') ?? '',
      backdropUrl: _optionalString(map, 'backdrop_url') ?? '',
      allowedProfiles: allowedProfiles,
      filePath: _optionalString(map, 'file_path'),
    );
  }

  /// Decodes an [Episode] from a Firestore document ID and raw `fields`.
  static Episode episodeFromFields(String id, Map<String, Object?> fields) {
    final map = fromFirestoreFields(fields);
    return Episode(
      id: id,
      season: _requireInt(map, 'season'),
      episode: _requireInt(map, 'episode'),
      title: _optionalString(map, 'title') ?? '',
      filePath: _requireString(map, 'file_path'),
    );
  }

  /// Decodes a [Progress] from a Firestore document ID and raw `fields`.
  static Progress progressFromFields(String id, Map<String, Object?> fields) {
    final map = fromFirestoreFields(fields);
    return Progress(
      id: id,
      profileId: _requireString(map, 'profile_id'),
      mediaId: _requireString(map, 'media_id'),
      episodeId: _optionalString(map, 'episode_id'),
      positionSec: _requireInt(map, 'position_sec'),
      durationSec: _requireInt(map, 'duration_sec'),
      completed: _optionalBool(map, 'completed') ?? false,
      updatedAt: _requireDateTime(map, 'updated_at'),
    );
  }

  /// Encodes a [Progress] into Firestore REST `fields`.
  static Map<String, Object?> progressToFields(Progress progress) {
    return toFirestoreFields({
      'profile_id': progress.profileId,
      'media_id': progress.mediaId,
      if (progress.episodeId != null) 'episode_id': progress.episodeId,
      'position_sec': progress.positionSec,
      'duration_sec': progress.durationSec,
      'completed': progress.completed,
      'updated_at': progress.updatedAt.toUtc(),
    });
  }

  /// Decodes a [MediaRequest] from a Firestore document ID and raw `fields`.
  static MediaRequest mediaRequestFromFields(
    String id,
    Map<String, Object?> fields,
  ) {
    final map = fromFirestoreFields(fields);
    return MediaRequest(
      id: id,
      profileId: _requireString(map, 'profile_id'),
      tmdbId: _optionalInt(map, 'tmdb_id'),
      type: MediaType.fromWire(_requireString(map, 'type')),
      title: _requireString(map, 'title'),
      posterUrl: _optionalString(map, 'poster_url'),
      status: RequestStatus.fromWire(_requireString(map, 'status')),
      progressPercent: _optionalInt(map, 'progress_percent'),
      createdAt: _optionalDateTime(map, 'created_at'),
    );
  }

  /// Encodes a [MediaRequest] into Firestore REST `fields`.
  static Map<String, Object?> mediaRequestToFields(MediaRequest request) {
    return toFirestoreFields({
      'profile_id': request.profileId,
      if (request.tmdbId != null) 'tmdb_id': request.tmdbId,
      'type': request.type.wireValue,
      'title': request.title,
      if (request.posterUrl != null) 'poster_url': request.posterUrl,
      'status': request.status.wireValue,
      if (request.progressPercent != null)
        'progress_percent': request.progressPercent,
      if (request.createdAt != null) 'created_at': request.createdAt!.toUtc(),
    });
  }

  static String _requireString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is String) return value;
    throw FirestoreException('Missing or invalid string field "$key"');
  }

  static String? _optionalString(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is String ? value : null;
  }

  static bool? _optionalBool(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is bool ? value : null;
  }

  static int _requireInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is int) return value;
    throw FirestoreException('Missing or invalid int field "$key"');
  }

  static int? _optionalInt(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is int ? value : null;
  }

  static DateTime _requireDateTime(Map<String, Object?> map, String key) {
    final parsed = _optionalDateTime(map, key);
    if (parsed != null) return parsed;
    throw FirestoreException('Missing or invalid timestamp field "$key"');
  }

  static DateTime? _optionalDateTime(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is DateTime) return value.toUtc();
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toUtc();
    }
    return null;
  }
}
