import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Five switchable visual theme presets for live comparison on the real catalog.
enum AppThemePreset {
  infuse('infuse'),
  netflix('netflix'),
  plex('plex'),
  mubi('mubi'),
  googleTv('googleTv');

  const AppThemePreset(this.storageKey);

  /// Stable key persisted in `SharedPreferences`.
  final String storageKey;

  /// Parses a stored preset key, falling back to [AppThemePreset.netflix].
  static AppThemePreset fromStorageKey(String? key) {
    for (final preset in values) {
      if (preset.storageKey == key) return preset;
    }
    return AppThemePreset.netflix;
  }
}

/// Card presentation format driven by the active [AppThemePreset].
enum CatalogCardLayout {
  /// Classic 2:3 vertical posters.
  poster,

  /// Wide 16:9 backdrop cards (Infuse / MUBI style).
  landscape,

  /// 16:9 backdrop cards for Continue Watching and 2:3 posters for catalog rows.
  mixedContinueLandscape,
}

/// Preset-specific design & layout tokens exposed through [ThemeData.extension].
final class CinematexThemeTokens extends ThemeExtension<CinematexThemeTokens> {
  const CinematexThemeTokens({
    required this.preset,
    required this.cardRadius,
    required this.focusColor,
    required this.focusBorderWidth,
    required this.heroScrimBottom,
    required this.glassSurface,
    required this.progressTrackColor,
    required this.progressFillColor,
    required this.cardLayout,
    required this.heroHeight,
    required this.heroFullBleed,
    required this.heroCentered,
    required this.heroShowPosterThumb,
    required this.sectionSpacing,
    required this.sectionHeaderUppercase,
    required this.showSectionCounts,
    required this.showRailDivider,
    required this.railExtendedBreakpoint,
  });

  final AppThemePreset preset;
  final double cardRadius;
  final Color focusColor;
  final double focusBorderWidth;
  final Color heroScrimBottom;
  final Color glassSurface;
  final Color progressTrackColor;
  final Color progressFillColor;

  /// Global layout properties that differentiate each theme preset structurally.
  final CatalogCardLayout cardLayout;
  final double heroHeight;
  final bool heroFullBleed;
  final bool heroCentered;
  final bool heroShowPosterThumb;
  final double sectionSpacing;
  final bool sectionHeaderUppercase;
  final bool showSectionCounts;
  final bool showRailDivider;
  final double railExtendedBreakpoint;

  /// Whether cards should render as 16:9 landscape for the given context.
  bool useLandscapeCards({bool isContinueWatching = false}) {
    return switch (cardLayout) {
      CatalogCardLayout.poster => false,
      CatalogCardLayout.landscape => true,
      CatalogCardLayout.mixedContinueLandscape => isContinueWatching,
    };
  }

  /// Recommended card width matching the active [cardLayout].
  double cardWidth({bool isContinueWatching = false}) {
    if (useLandscapeCards(isContinueWatching: isContinueWatching)) {
      return preset == AppThemePreset.mubi ? 280 : 260;
    }
    return preset == AppThemePreset.plex ? 150 : 156;
  }

  /// Retrieves [CinematexThemeTokens] from the current [ThemeData].
  static CinematexThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<CinematexThemeTokens>() ??
        _tokensFor(AppThemePreset.netflix);
  }

  @override
  CinematexThemeTokens copyWith({
    AppThemePreset? preset,
    double? cardRadius,
    Color? focusColor,
    double? focusBorderWidth,
    Color? heroScrimBottom,
    Color? glassSurface,
    Color? progressTrackColor,
    Color? progressFillColor,
    CatalogCardLayout? cardLayout,
    double? heroHeight,
    bool? heroFullBleed,
    bool? heroCentered,
    bool? heroShowPosterThumb,
    double? sectionSpacing,
    bool? sectionHeaderUppercase,
    bool? showSectionCounts,
    bool? showRailDivider,
    double? railExtendedBreakpoint,
  }) {
    return CinematexThemeTokens(
      preset: preset ?? this.preset,
      cardRadius: cardRadius ?? this.cardRadius,
      focusColor: focusColor ?? this.focusColor,
      focusBorderWidth: focusBorderWidth ?? this.focusBorderWidth,
      heroScrimBottom: heroScrimBottom ?? this.heroScrimBottom,
      glassSurface: glassSurface ?? this.glassSurface,
      progressTrackColor: progressTrackColor ?? this.progressTrackColor,
      progressFillColor: progressFillColor ?? this.progressFillColor,
      cardLayout: cardLayout ?? this.cardLayout,
      heroHeight: heroHeight ?? this.heroHeight,
      heroFullBleed: heroFullBleed ?? this.heroFullBleed,
      heroCentered: heroCentered ?? this.heroCentered,
      heroShowPosterThumb: heroShowPosterThumb ?? this.heroShowPosterThumb,
      sectionSpacing: sectionSpacing ?? this.sectionSpacing,
      sectionHeaderUppercase:
          sectionHeaderUppercase ?? this.sectionHeaderUppercase,
      showSectionCounts: showSectionCounts ?? this.showSectionCounts,
      showRailDivider: showRailDivider ?? this.showRailDivider,
      railExtendedBreakpoint:
          railExtendedBreakpoint ?? this.railExtendedBreakpoint,
    );
  }

  @override
  CinematexThemeTokens lerp(CinematexThemeTokens? other, double t) {
    if (other == null) return this;
    return CinematexThemeTokens(
      preset: t < 0.5 ? preset : other.preset,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t) ?? cardRadius,
      focusColor: Color.lerp(focusColor, other.focusColor, t) ?? focusColor,
      focusBorderWidth:
          lerpDouble(focusBorderWidth, other.focusBorderWidth, t) ??
          focusBorderWidth,
      heroScrimBottom:
          Color.lerp(heroScrimBottom, other.heroScrimBottom, t) ??
          heroScrimBottom,
      glassSurface:
          Color.lerp(glassSurface, other.glassSurface, t) ?? glassSurface,
      progressTrackColor:
          Color.lerp(progressTrackColor, other.progressTrackColor, t) ??
          progressTrackColor,
      progressFillColor:
          Color.lerp(progressFillColor, other.progressFillColor, t) ??
          progressFillColor,
      cardLayout: t < 0.5 ? cardLayout : other.cardLayout,
      heroHeight: lerpDouble(heroHeight, other.heroHeight, t) ?? heroHeight,
      heroFullBleed: t < 0.5 ? heroFullBleed : other.heroFullBleed,
      heroCentered: t < 0.5 ? heroCentered : other.heroCentered,
      heroShowPosterThumb: t < 0.5
          ? heroShowPosterThumb
          : other.heroShowPosterThumb,
      sectionSpacing:
          lerpDouble(sectionSpacing, other.sectionSpacing, t) ?? sectionSpacing,
      sectionHeaderUppercase: t < 0.5
          ? sectionHeaderUppercase
          : other.sectionHeaderUppercase,
      showSectionCounts: t < 0.5 ? showSectionCounts : other.showSectionCounts,
      showRailDivider: t < 0.5 ? showRailDivider : other.showRailDivider,
      railExtendedBreakpoint:
          lerpDouble(railExtendedBreakpoint, other.railExtendedBreakpoint, t) ??
          railExtendedBreakpoint,
    );
  }
}

/// Builds a complete Material 3 [ThemeData] for the selected [AppThemePreset].
ThemeData buildCinematexTheme(AppThemePreset preset) {
  final tokens = _tokensFor(preset);

  return switch (preset) {
    AppThemePreset.infuse => _buildDarkTheme(
      tokens: tokens,
      scaffoldBg: const Color(0xFF000000),
      surface: const Color(0xFF0E0E10),
      surfaceContainer: const Color(0xFF17171B),
      primary: const Color(0xFFFFFFFF),
      onPrimary: const Color(0xFF000000),
      secondary: const Color(0xFF8E8E93),
    ),
    AppThemePreset.netflix => _buildDarkTheme(
      tokens: tokens,
      scaffoldBg: const Color(0xFF0B0B0E),
      surface: const Color(0xFF141419),
      surfaceContainer: const Color(0xFF1D1D24),
      primary: const Color(0xFFE50914),
      onPrimary: const Color(0xFFFFFFFF),
      secondary: const Color(0xFFB3B3B3),
    ),
    AppThemePreset.plex => _buildDarkTheme(
      tokens: tokens,
      scaffoldBg: const Color(0xFF121417),
      surface: const Color(0xFF1A1D22),
      surfaceContainer: const Color(0xFF23272E),
      primary: const Color(0xFFE5A00D),
      onPrimary: const Color(0xFF121417),
      secondary: const Color(0xFFCC7B19),
    ),
    AppThemePreset.mubi => _buildDarkTheme(
      tokens: tokens,
      scaffoldBg: const Color(0xFF08080A),
      surface: const Color(0xFF111216),
      surfaceContainer: const Color(0xFF191B21),
      primary: const Color(0xFF00D4AA),
      onPrimary: const Color(0xFF061512),
      secondary: const Color(0xFF4EA8DE),
    ),
    AppThemePreset.googleTv => _buildGoogleTvTheme(tokens),
  };
}

CinematexThemeTokens _tokensFor(AppThemePreset preset) {
  return switch (preset) {
    AppThemePreset.infuse => const CinematexThemeTokens(
      preset: AppThemePreset.infuse,
      cardRadius: 16,
      focusColor: Color(0xFFFFFFFF),
      focusBorderWidth: 2.0,
      heroScrimBottom: Color(0xFF000000),
      glassSurface: Color(0xB818181C),
      progressTrackColor: Color(0x4DFFFFFF),
      progressFillColor: Color(0xFFFFFFFF),
      cardLayout: CatalogCardLayout.landscape,
      heroHeight: 320,
      heroFullBleed: false,
      heroCentered: true,
      heroShowPosterThumb: false,
      sectionSpacing: 28,
      sectionHeaderUppercase: false,
      showSectionCounts: false,
      showRailDivider: false,
      railExtendedBreakpoint: 1280,
    ),
    AppThemePreset.netflix => const CinematexThemeTokens(
      preset: AppThemePreset.netflix,
      cardRadius: 8,
      focusColor: Color(0xFFE50914),
      focusBorderWidth: 2.6,
      heroScrimBottom: Color(0xFF0B0B0E),
      glassSurface: Color(0xCC141419),
      progressTrackColor: Color(0x4DFFFFFF),
      progressFillColor: Color(0xFFE50914),
      cardLayout: CatalogCardLayout.poster,
      heroHeight: 300,
      heroFullBleed: true,
      heroCentered: false,
      heroShowPosterThumb: false,
      sectionSpacing: 20,
      sectionHeaderUppercase: false,
      showSectionCounts: false,
      showRailDivider: false,
      railExtendedBreakpoint: 1280,
    ),
    AppThemePreset.plex => const CinematexThemeTokens(
      preset: AppThemePreset.plex,
      cardRadius: 12,
      focusColor: Color(0xFFE5A00D),
      focusBorderWidth: 2.4,
      heroScrimBottom: Color(0xFF121417),
      glassSurface: Color(0xCC1E2228),
      progressTrackColor: Color(0x4DFFFFFF),
      progressFillColor: Color(0xFFE5A00D),
      cardLayout: CatalogCardLayout.poster,
      heroHeight: 220,
      heroFullBleed: false,
      heroCentered: false,
      heroShowPosterThumb: true,
      sectionSpacing: 24,
      sectionHeaderUppercase: false,
      showSectionCounts: true,
      showRailDivider: true,
      railExtendedBreakpoint: 1280,
    ),
    AppThemePreset.mubi => const CinematexThemeTokens(
      preset: AppThemePreset.mubi,
      cardRadius: 4,
      focusColor: Color(0xFF00D4AA),
      focusBorderWidth: 2.0,
      heroScrimBottom: Color(0xFF08080A),
      glassSurface: Color(0xD9111216),
      progressTrackColor: Color(0x40FFFFFF),
      progressFillColor: Color(0xFF00D4AA),
      cardLayout: CatalogCardLayout.landscape,
      heroHeight: 280,
      heroFullBleed: true,
      heroCentered: false,
      heroShowPosterThumb: false,
      sectionSpacing: 32,
      sectionHeaderUppercase: true,
      showSectionCounts: false,
      showRailDivider: true,
      railExtendedBreakpoint: 1200,
    ),
    AppThemePreset.googleTv => const CinematexThemeTokens(
      preset: AppThemePreset.googleTv,
      cardRadius: 14,
      focusColor: Color(0xFF8AB4F8),
      focusBorderWidth: 2.4,
      heroScrimBottom: Color(0xFF111318),
      glassSurface: Color(0xCC1D2027),
      progressTrackColor: Color(0x4DFFFFFF),
      progressFillColor: Color(0xFF8AB4F8),
      cardLayout: CatalogCardLayout.mixedContinueLandscape,
      heroHeight: 250,
      heroFullBleed: false,
      heroCentered: false,
      heroShowPosterThumb: false,
      sectionSpacing: 24,
      sectionHeaderUppercase: false,
      showSectionCounts: false,
      showRailDivider: false,
      railExtendedBreakpoint: 1100,
    ),
  };
}

ThemeData _buildDarkTheme({
  required CinematexThemeTokens tokens,
  required Color scaffoldBg,
  required Color surface,
  required Color surfaceContainer,
  required Color primary,
  required Color onPrimary,
  required Color secondary,
}) {
  final baseScheme = ColorScheme.fromSeed(
    seedColor: primary,
    brightness: Brightness.dark,
  );
  final colorScheme = baseScheme.copyWith(
    primary: primary,
    onPrimary: onPrimary,
    secondary: secondary,
    surface: surface,
    surfaceContainerHigh: surfaceContainer,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: scaffoldBg,
    cardTheme: CardThemeData(
      color: surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: primary.withValues(alpha: 0.2),
      selectedIconTheme: IconThemeData(color: primary),
      minExtendedWidth: 184,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: primary.withValues(alpha: 0.2),
    ),
    extensions: [tokens],
  );
}

ThemeData _buildGoogleTvTheme(CinematexThemeTokens tokens) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF8AB4F8),
    brightness: Brightness.dark,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: const Color(0xFF111318),
    cardTheme: CardThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(minExtendedWidth: 184),
    extensions: [tokens],
  );
}
