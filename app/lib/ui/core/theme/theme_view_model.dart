import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/services/core_providers.dart';
import 'app_theme_preset.dart';

/// ViewModel managing the active [AppThemePreset] with persistence.
class ThemePresetViewModel extends AsyncNotifier<AppThemePreset> {
  @override
  Future<AppThemePreset> build() async {
    final prefs = ref.watch(appPreferencesStorageProvider);
    final stored = await prefs.readThemePreset();
    return AppThemePreset.fromStorageKey(stored);
  }

  /// Switches the active theme immediately and saves it locally.
  Future<void> setPreset(AppThemePreset preset) async {
    state = AsyncData(preset);
    await ref
        .read(appPreferencesStorageProvider)
        .saveThemePreset(preset.storageKey);
  }
}

final themePresetViewModelProvider =
    AsyncNotifierProvider<ThemePresetViewModel, AppThemePreset>(
      ThemePresetViewModel.new,
    );
