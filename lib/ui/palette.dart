import 'package:flutter/material.dart';

class VusePalette {
  const VusePalette({
    required this.brightness,
    required this.surface,
    required this.surfaceContainerLowest,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.surfaceBright,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.inversePrimary,
    required this.lit,
    required this.onLit,
    required this.onLitMuted,
    required this.litAction,
    required this.onLitAction,
    required this.emphasis,
    required this.onEmphasis,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.outlineVariant,
    required this.recording,
    required this.matches,
    required this.revisit,
    required this.unverified,
    required this.onKind,
    required this.matchesContainer,
    required this.onMatchesContainer,
    required this.revisitContainer,
    required this.onRevisitContainer,
    required this.unverifiedContainer,
    required this.onUnverifiedContainer,
    required this.glow,
    required this.glowDeep,
  });

  final Brightness brightness;
  final Color surface;
  final Color surfaceContainerLowest;
  final Color surfaceContainerLow;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;
  final Color surfaceBright;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color onSecondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiary;
  final Color onTertiary;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;
  final Color error;
  final Color onError;
  final Color errorContainer;
  final Color onErrorContainer;
  final Color inversePrimary;
  final Color lit;
  final Color onLit;
  final Color onLitMuted;
  final Color litAction;
  final Color onLitAction;
  final Color emphasis;
  final Color onEmphasis;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outline;
  final Color outlineVariant;
  final Color recording;
  final Color matches;
  final Color revisit;
  final Color unverified;
  final Color onKind;
  final Color matchesContainer;
  final Color onMatchesContainer;
  final Color revisitContainer;
  final Color onRevisitContainer;
  final Color unverifiedContainer;
  final Color onUnverifiedContainer;
  final Color glow;
  final Color glowDeep;

  static const dark = VusePalette(
    brightness: Brightness.dark,
    surface: Color(0xFF070B1C),
    surfaceContainerLowest: Color(0xFF05081A),
    surfaceContainerLow: Color(0xFF0C1330),
    surfaceContainer: Color(0xFF111A3E),
    surfaceContainerHigh: Color(0xFF18234D),
    surfaceContainerHighest: Color(0xFF202D5E),
    surfaceBright: Color(0xFF2A3870),
    primary: Color(0xFFA9C0FF),
    onPrimary: Color(0xFF0A1440),
    primaryContainer: Color(0xFF26398A),
    onPrimaryContainer: Color(0xFFDDE5FF),
    secondary: Color(0xFFB4C1EE),
    onSecondary: Color(0xFF17204A),
    secondaryContainer: Color(0xFF2B3E94),
    onSecondaryContainer: Color(0xFFE3E9FF),
    tertiary: Color(0xFFC6CEF6),
    onTertiary: Color(0xFF1A2250),
    tertiaryContainer: Color(0xFF323F7E),
    onTertiaryContainer: Color(0xFFE2E6FF),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    inversePrimary: Color(0xFF3550B8),
    lit: Color(0xFFDCE4FF),
    onLit: Color(0xFF0A1440),
    onLitMuted: Color(0xFF3D4A80),
    litAction: Color(0xFF111A3E),
    onLitAction: Color(0xFFE6EAFF),
    emphasis: Color(0xFF9DB7FF),
    onEmphasis: Color(0xFF06102F),
    onSurface: Color(0xFFE6EAFF),
    onSurfaceVariant: Color(0xFF9AA3C7),
    outline: Color(0xFF3A4677),
    outlineVariant: Color(0xFF253064),
    recording: Color(0xFFFF7A6E),
    matches: Color(0xFF7DE3BE),
    revisit: Color(0xFFFFC66E),
    unverified: Color(0xFFB9BEDB),
    onKind: Color(0xFF07102E),
    matchesContainer: Color(0xFF0D3830),
    onMatchesContainer: Color(0xFFC6F7E4),
    revisitContainer: Color(0xFF42330B),
    onRevisitContainer: Color(0xFFFFE4AC),
    unverifiedContainer: Color(0xFF242A4A),
    onUnverifiedContainer: Color(0xFFDEE1F3),
    glow: Color(0xFF2B49C8),
    glowDeep: Color(0xFF0E1A55),
  );

  static const light = VusePalette(
    brightness: Brightness.light,
    surface: Color(0xFFF4F6FF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFEEF1FD),
    surfaceContainer: Color(0xFFE9EDFB),
    surfaceContainerHigh: Color(0xFFE1E6F8),
    surfaceContainerHighest: Color(0xFFD8DEF4),
    surfaceBright: Color(0xFFFFFFFF),
    primary: Color(0xFF2F55D4),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDCE4FF),
    onPrimaryContainer: Color(0xFF0A1440),
    secondary: Color(0xFF4A5A9A),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFD2DBFF),
    onSecondaryContainer: Color(0xFF0E1A55),
    tertiary: Color(0xFF55608F),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFDDE1F7),
    onTertiaryContainer: Color(0xFF141C47),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    inversePrimary: Color(0xFFA9C0FF),
    lit: Color(0xFF6E97FF),
    onLit: Color(0xFF07102E),
    onLitMuted: Color(0xFF1E2C66),
    litAction: Color(0xFF07102E),
    onLitAction: Color(0xFFF4F6FF),
    emphasis: Color(0xFF2F55D4),
    onEmphasis: Color(0xFFFFFFFF),
    onSurface: Color(0xFF07102E),
    onSurfaceVariant: Color(0xFF4A5378),
    outline: Color(0xFF7C84A8),
    outlineVariant: Color(0xFFC7CDE6),
    recording: Color(0xFFC8392D),
    matches: Color(0xFF1F9E74),
    revisit: Color(0xFFC98A1E),
    unverified: Color(0xFF7C84B8),
    onKind: Color(0xFFFFFFFF),
    matchesContainer: Color(0xFFD4F4E8),
    onMatchesContainer: Color(0xFF0B3D2D),
    revisitContainer: Color(0xFFFFEDCC),
    onRevisitContainer: Color(0xFF452F05),
    unverifiedContainer: Color(0xFFE4E6F4),
    onUnverifiedContainer: Color(0xFF262C4F),
    glow: Color(0xFF9DB7FF),
    glowDeep: Color(0xFFC9D6FF),
  );
}

abstract final class VuseColors {
  static VusePalette current = VusePalette.dark;

  static Color get surface => current.surface;
  static Color get surfaceContainerLowest => current.surfaceContainerLowest;
  static Color get surfaceContainerLow => current.surfaceContainerLow;
  static Color get surfaceContainer => current.surfaceContainer;
  static Color get surfaceContainerHigh => current.surfaceContainerHigh;
  static Color get surfaceContainerHighest => current.surfaceContainerHighest;
  static Color get surfaceBright => current.surfaceBright;
  static Color get primary => current.primary;
  static Color get onPrimary => current.onPrimary;
  static Color get primaryContainer => current.primaryContainer;
  static Color get onPrimaryContainer => current.onPrimaryContainer;
  static Color get secondary => current.secondary;
  static Color get onSecondary => current.onSecondary;
  static Color get secondaryContainer => current.secondaryContainer;
  static Color get onSecondaryContainer => current.onSecondaryContainer;
  static Color get lit => current.lit;
  static Color get onLit => current.onLit;
  static Color get onLitMuted => current.onLitMuted;
  static Color get litAction => current.litAction;
  static Color get onLitAction => current.onLitAction;
  static Color get emphasis => current.emphasis;
  static Color get onEmphasis => current.onEmphasis;
  static Color get onSurface => current.onSurface;
  static Color get onSurfaceVariant => current.onSurfaceVariant;
  static Color get outline => current.outline;
  static Color get outlineVariant => current.outlineVariant;
  static Color get recording => current.recording;
  static Color get matches => current.matches;
  static Color get revisit => current.revisit;
  static Color get unverified => current.unverified;
  static Color get onKind => current.onKind;
  static Color get matchesContainer => current.matchesContainer;
  static Color get onMatchesContainer => current.onMatchesContainer;
  static Color get revisitContainer => current.revisitContainer;
  static Color get onRevisitContainer => current.onRevisitContainer;
  static Color get unverifiedContainer => current.unverifiedContainer;
  static Color get onUnverifiedContainer => current.onUnverifiedContainer;
  static Color get glow => current.glow;
  static Color get glowDeep => current.glowDeep;
}
