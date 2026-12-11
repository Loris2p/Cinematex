import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core_providers.dart';

/// User-selectable HDR / SDR rendering mode passed to `libmpv`.
enum HdrDisplayMode {
  auto('auto'),
  forceSdr('force_sdr'),
  hdr('hdr');

  const HdrDisplayMode(this.storageKey);

  final String storageKey;

  static HdrDisplayMode fromStorageKey(String? key) {
    for (final mode in values) {
      if (mode.storageKey == key) return mode;
    }
    return HdrDisplayMode.auto;
  }
}

/// ViewModel managing local Freebox FTP configuration (`mafreebox.freebox.fr` default).
class FtpConfigViewModel extends AsyncNotifier<FtpConfig> {
  @override
  Future<FtpConfig> build() async {
    return ref.watch(appPreferencesStorageProvider).readFtpConfig();
  }

  Future<void> updateConfig(FtpConfig config) async {
    state = AsyncData(config);
    await ref.read(appPreferencesStorageProvider).saveFtpConfig(config);
  }
}

final ftpConfigViewModelProvider =
    AsyncNotifierProvider<FtpConfigViewModel, FtpConfig>(
      FtpConfigViewModel.new,
    );

/// Derived [FtpUrlBuilder] reflecting the current [FtpConfig].
final ftpUrlBuilderProvider = Provider<FtpUrlBuilder>((ref) {
  final config =
      ref.watch(ftpConfigViewModelProvider).asData?.value ?? const FtpConfig();
  return FtpUrlBuilder(config: config);
});

/// ViewModel managing HDR / SDR tone-mapping display preference.
class HdrModeViewModel extends AsyncNotifier<HdrDisplayMode> {
  @override
  Future<HdrDisplayMode> build() async {
    final stored = await ref.watch(appPreferencesStorageProvider).readHdrMode();
    return HdrDisplayMode.fromStorageKey(stored);
  }

  Future<void> setMode(HdrDisplayMode mode) async {
    state = AsyncData(mode);
    await ref.read(appPreferencesStorageProvider).saveHdrMode(mode.storageKey);
  }
}

final hdrModeViewModelProvider =
    AsyncNotifierProvider<HdrModeViewModel, HdrDisplayMode>(
      HdrModeViewModel.new,
    );
