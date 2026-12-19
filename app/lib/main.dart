import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.linux &&
          defaultTargetPlatform != TargetPlatform.android)) {
    MediaKit.ensureInitialized();
  }
  runApp(
    ProviderScope(
      retry: (retryCount, error) => null,
      child: const CinematexApp(),
    ),
  );
}
