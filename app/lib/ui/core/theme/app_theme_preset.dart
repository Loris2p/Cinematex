import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Switchable accent colors applied on top of the unified Android TV layout.
enum AppThemePreset {
  blue('blue', Color(0xFF8AB4F8)),
  red('red', Color(0xFFE50914)),
  amber('amber', Color(0xFFE5A00D)),
  mint('mint', Color(0xFF00D4AA)),
  purple('purple', Color(0xFFB388FF)),
  white('white', Color(0xFFFFFFFF));

  const AppThemePreset(this.storageKey, this.accentColor);

  /// Stable key persisted in `SharedPreferences`.
  final String storageKey;

  /// Primary accent color used for seeding, focus rings and progress indicators.
  final Color accentColor;

  /// Parses a stored key (including legacy preset keys), falling back to
  /// [AppThemePreset.blue].
  static AppThemePreset fromStorageKey(String? key) {
    for (final preset in values) {
      if (preset.storageKey == key) return preset;
    }
    return switch (key) {
      'googleTv' => AppThemePreset.blue,
      'netflix' => AppThemePreset.red,
      'plex' => AppThemePreset.amber,
      'mubi' => AppThemePreset.mint,
      'infuse' => AppThemePreset.white,
      _ => AppThemePreset.blue,
    };
  }
}

/// Card presentation format driven by the active [CinematexThemeTokens].
enum CatalogCardLayout {
  /// Classic 2:3 vertical posters.
  poster,

  /// Wide 16:9 backdrop cards.
  landscape,

  /// 16:9 backdrop cards for Continue Watching and 2:3 posters for catalog rows.
  mixedContinueLandscape,
}

/// Design & layout tokens exposed through [ThemeData.extension].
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

  /// Global layout properties for the Android TV interface.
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
      return 260;
    }
    return 156;
  }

  /// Retrieves [CinematexThemeTokens] from the current [ThemeData].
  static CinematexThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<CinematexThemeTokens>() ??
        _tokensFor(AppThemePreset.blue);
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

/// Builds the Android TV Material 3 [ThemeData] tinted with [preset].
ThemeData buildCinematexTheme(AppThemePreset preset) {
  final tokens = _tokensFor(preset);
  final baseScheme = ColorScheme.fromSeed(
    seedColor: preset.accentColor,
    brightness: Brightness.dark,
  );
  final colorScheme = preset == AppThemePreset.white
      ? baseScheme.copyWith(
          primary: const Color(0xFFFFFFFF),
          onPrimary: const Color(0xFF000000),
        )
      : baseScheme;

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

CinematexThemeTokens _tokensFor(AppThemePreset preset) {
  return CinematexThemeTokens(
    preset: preset,
    cardRadius: 14,
    focusColor: preset.accentColor,
    focusBorderWidth: 2.4,
    heroScrimBottom: const Color(0xFF111318),
    glassSurface: const Color(0xCC1D2027),
    progressTrackColor: const Color(0x4DFFFFFF),
    progressFillColor: preset.accentColor,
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
  );
}
