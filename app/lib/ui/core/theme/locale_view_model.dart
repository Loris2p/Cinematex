import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/services/core_providers.dart';

/// ViewModel managing the user-selected interface locale (`null` = system default).
class LocaleViewModel extends AsyncNotifier<Locale?> {
  @override
  Future<Locale?> build() async {
    final code = await ref
        .watch(appPreferencesStorageProvider)
        .readLocaleCode();
    if (code == null || code.isEmpty) return null;
    return Locale(code);
  }

  /// Updates the active locale (`null` resets to system default).
  Future<void> setLocale(Locale? locale) async {
    state = AsyncData(locale);
    await ref
        .read(appPreferencesStorageProvider)
        .saveLocaleCode(locale?.languageCode);
  }
}

final localeViewModelProvider = AsyncNotifierProvider<LocaleViewModel, Locale?>(
  LocaleViewModel.new,
);
