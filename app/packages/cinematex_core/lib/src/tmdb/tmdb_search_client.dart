import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../errors.dart';
import '../models/models.dart';

/// Minimal TMDB v3 search client used exclusively by the reader app
/// to assist users when submitting programme requests.
final class TmdbSearchClient {
  TmdbSearchClient({
    required this._readingToken,
    required this._httpClient,
    this._timeout = const Duration(seconds: 10),
    Uri? baseUri,
    String imageBaseUrl = 'https://image.tmdb.org/t/p/w500',
  }) : _baseUri = baseUri ?? Uri.parse('https://api.themoviedb.org/3'),
       _imageBaseUrl = imageBaseUrl.replaceAll(RegExp(r'/+$'), '');

  final String _readingToken;
  final http.Client _httpClient;
  final Duration _timeout;
  final Uri _baseUri;
  final String _imageBaseUrl;

  /// Searches movies on TMDB (`/search/movie`).
  Future<List<TmdbSearchResult>> searchMovies(
    String query, {
    String language = 'fr-FR',
    int? year,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <TmdbSearchResult>[];

    final params = <String, String>{
      'query': trimmed,
      'language': language,
      if (year != null) 'year': year.toString(),
    };
    return _search(
      endpoint: 'search/movie',
      params: params,
      type: MediaType.movie,
    );
  }

  /// Searches TV series on TMDB (`/search/tv`).
  Future<List<TmdbSearchResult>> searchSeries(
    String query, {
    String language = 'fr-FR',
    int? firstAirDateYear,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <TmdbSearchResult>[];

    final params = <String, String>{
      'query': trimmed,
      'language': language,
      if (firstAirDateYear != null)
        'first_air_date_year': firstAirDateYear.toString(),
    };
    return _search(
      endpoint: 'search/tv',
      params: params,
      type: MediaType.series,
    );
  }

  /// Searches either movies or series based on [type].
  Future<List<TmdbSearchResult>> search({
    required String query,
    required MediaType type,
    String language = 'fr-FR',
  }) {
    return switch (type) {
      MediaType.movie => searchMovies(query, language: language),
      MediaType.series => searchSeries(query, language: language),
    };
  }

  /// Fetches enriched metadata and best transparent title logo for a movie
  /// (`/movie/{id}`) or TV series (`/tv/{id}`).
  ///
  /// Returns `null` when no reading token is configured.
  Future<TmdbMediaDetails?> fetchDetails({
    required int tmdbId,
    required MediaType type,
    String language = 'fr-FR',
  }) async {
    if (_readingToken.isEmpty) {
      return null;
    }

    final endpoint = type == MediaType.movie ? 'movie/$tmdbId' : 'tv/$tmdbId';
    final langCode = language.split(RegExp('[-_]')).first.toLowerCase();
    final includeImageLangs = langCode == 'en'
        ? 'en,null'
        : '$langCode,en,null';

    final basePath = _baseUri.path.replaceAll(RegExp(r'/+$'), '');
    final uri = _baseUri.replace(
      path: '$basePath/$endpoint',
      queryParameters: {
        'language': language,
        'append_to_response': 'images',
        'include_image_language': includeImageLangs,
      },
    );

    final http.Response response;
    try {
      response = await _httpClient
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $_readingToken',
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);
    } on TimeoutException catch (e) {
      throw NetworkException('TMDB details request timed out', cause: e);
    } on Object catch (e) {
      throw NetworkException('TMDB details request failed', cause: e);
    }

    final decoded = _tryDecodeMap(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final statusMessage = decoded?['status_message'] as String?;
      throw TmdbException(
        statusMessage ?? 'TMDB details failed (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    if (decoded == null) return null;

    final dateField = type == MediaType.movie
        ? decoded['release_date'] as String?
        : decoded['first_air_date'] as String?;
    final releaseYear = _parseYear(dateField);

    final rawVote = decoded['vote_average'];
    final voteAverage = (rawVote is num && rawVote > 0)
        ? rawVote.toDouble()
        : null;

    final genres = <String>[];
    final rawGenres = decoded['genres'];
    if (rawGenres is List<Object?>) {
      for (final item in rawGenres) {
        if (item is Map<String, Object?>) {
          final name = item['name'] as String?;
          if (name != null && name.isNotEmpty) {
            genres.add(name);
          }
        }
      }
    }

    final rawRuntime = decoded['runtime'];
    final runtimeMinutes =
        (type == MediaType.movie && rawRuntime is num && rawRuntime > 0)
        ? rawRuntime.round()
        : null;

    final rawSeasons = decoded['number_of_seasons'];
    final numberOfSeasons =
        (type == MediaType.series && rawSeasons is num && rawSeasons > 0)
        ? rawSeasons.round()
        : null;

    final logoUrl = _pickBestLogoUrl(
      images: decoded['images'],
      preferredLang: langCode,
    );

    return TmdbMediaDetails(
      tmdbId: tmdbId,
      type: type,
      releaseYear: releaseYear,
      voteAverage: voteAverage,
      genres: genres,
      runtimeMinutes: runtimeMinutes,
      numberOfSeasons: numberOfSeasons,
      logoUrl: logoUrl,
    );
  }

  String? _pickBestLogoUrl({
    required Object? images,
    required String preferredLang,
  }) {
    if (images is! Map<String, Object?>) return null;
    final rawLogos = images['logos'];
    if (rawLogos is! List<Object?>) return null;

    String? pickForLang(String? targetLang, {bool matchAny = false}) {
      for (final item in rawLogos) {
        if (item is! Map<String, Object?>) continue;
        final filePath = item['file_path'] as String?;
        if (filePath == null || filePath.isEmpty) continue;
        // CachedNetworkImage decodes raster formats only (skip SVG logos).
        if (filePath.toLowerCase().endsWith('.svg')) continue;
        final lang = (item['iso_639_1'] as String?)?.toLowerCase();
        if (matchAny || lang == targetLang) {
          return '$_imageBaseUrl$filePath';
        }
      }
      return null;
    }

    return pickForLang(preferredLang) ??
        (preferredLang != 'en' ? pickForLang('en') : null) ??
        pickForLang(null) ??
        pickForLang(null, matchAny: true);
  }

  Future<List<TmdbSearchResult>> _search({
    required String endpoint,
    required Map<String, String> params,
    required MediaType type,
  }) async {
    if (_readingToken.isEmpty) {
      throw const TmdbException('TMDB reading token is not configured');
    }

    final basePath = _baseUri.path.replaceAll(RegExp(r'/+$'), '');
    final uri = _baseUri.replace(
      path: '$basePath/$endpoint',
      queryParameters: params,
    );

    final http.Response response;
    try {
      response = await _httpClient
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $_readingToken',
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);
    } on TimeoutException catch (e) {
      throw NetworkException('TMDB search timed out', cause: e);
    } on Object catch (e) {
      throw NetworkException('TMDB search failed', cause: e);
    }

    final decoded = _tryDecodeMap(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final statusMessage = decoded?['status_message'] as String?;
      throw TmdbException(
        statusMessage ?? 'TMDB search failed (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
      );
    }

    final rawResults = decoded?['results'];
    if (rawResults is! List<Object?>) {
      return const <TmdbSearchResult>[];
    }

    final results = <TmdbSearchResult>[];
    for (final item in rawResults) {
      if (item is! Map<String, Object?>) continue;
      final id = item['id'];
      if (id is! int) continue;

      final title = type == MediaType.movie
          ? (item['title'] as String? ?? '')
          : (item['name'] as String? ?? '');
      if (title.isEmpty) continue;

      final overview = item['overview'] as String? ?? '';
      final posterPath = item['poster_path'] as String?;
      final posterUrl = (posterPath != null && posterPath.isNotEmpty)
          ? '$_imageBaseUrl$posterPath'
          : null;

      final dateField = type == MediaType.movie
          ? item['release_date'] as String?
          : item['first_air_date'] as String?;
      final releaseYear = _parseYear(dateField);

      results.add(
        TmdbSearchResult(
          tmdbId: id,
          type: type,
          title: title,
          overview: overview,
          posterUrl: posterUrl,
          releaseYear: releaseYear,
        ),
      );
    }
    return List<TmdbSearchResult>.unmodifiable(results);
  }

  static int? _parseYear(String? dateStr) {
    if (dateStr == null || dateStr.length < 4) return null;
    return int.tryParse(dateStr.substring(0, 4));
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
}
