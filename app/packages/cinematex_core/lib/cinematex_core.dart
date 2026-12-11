/// Pure Dart core library for Cinematex.
///
/// Provides immutable domain models, Firebase Auth & Firestore REST clients,
/// TMDB search client and Freebox local FTP URL builder.
library;

export 'src/auth/auth.dart';
export 'src/errors.dart';
export 'src/firestore/firestore.dart';
export 'src/ftp/ftp.dart';
export 'src/models/models.dart';
export 'src/tmdb/tmdb.dart';

/// Current package version of `cinematex_core`.
const String cinematexCoreVersion = '0.1.0';
