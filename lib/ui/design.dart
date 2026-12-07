import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../domain/learning_session.dart';
import 'l10n.dart';
import 'palette.dart';

export 'palette.dart';

final bool ambientMotion = !Platform.environment.containsKey('FLUTTER_TEST');

abstract final class VuseSpace {
  static const edge = 28.0;
  static const containerMargin = 12.0;
  static const containerPadding = 16.0;
}

abstract final class VuseRadius {
  static const container = 28.0;
  static const card = 20.0;
  static const quote = 16.0;
  static const emphasised = 24.0;
}

abstract final class VuseType {
  static const sans = 'Roboto';
  static const serif = 'serif';
  static const contentFigures = [FontFeature.liningFigures()];
  static const content = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
  );

  static const numeral = TextStyle(
    fontFamily: sans,
    fontSize: 44,
    fontWeight: FontWeight.w300,
    height: 1.1,
    letterSpacing: -0.5,
  );
  static const verdict = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 32,
    fontWeight: FontWeight.w400,
    height: 1.22,
    letterSpacing: -0.4,
  );
  static const materialTitle = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 32,
    fontWeight: FontWeight.w400,
    height: 1.15,
    letterSpacing: -0.5,
  );
  static const screenTitle = TextStyle(
    fontFamily: sans,
    fontSize: 26,
    fontWeight: FontWeight.w400,
    height: 1.25,
    letterSpacing: -0.2,
  );
  static const pullQuote = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 22,
    fontWeight: FontWeight.w400,
    height: 1.38,
    letterSpacing: -0.1,
  );
  static const contentSentence = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 20,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );
  static const contentBody = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 18,
    fontWeight: FontWeight.w400,
    height: 1.62,
  );
  static const contentRow = TextStyle(
    fontFamily: serif,
    fontFeatures: contentFigures,
    fontSize: 18,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );
  static const sectionLabel = TextStyle(
    fontFamily: sans,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
    letterSpacing: 0,
  );
  static const meta = TextStyle(
    fontFamily: sans,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.35,
    letterSpacing: 0.15,
  );
}

const vuseTextTheme = TextTheme(
  displayLarge: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 57,
    fontWeight: FontWeight.w300,
    height: 1.12,
    letterSpacing: -0.8,
  ),
  displayMedium: VuseType.numeral,
  displaySmall: VuseType.verdict,
  headlineLarge: VuseType.materialTitle,
  headlineMedium: VuseType.screenTitle,
  headlineSmall: VuseType.pullQuote,
  titleLarge: VuseType.contentSentence,
  titleMedium: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.4,
    letterSpacing: 0.1,
  ),
  titleSmall: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 14.5,
    fontWeight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0.1,
  ),
  bodyLarge: VuseType.contentBody,
  bodyMedium: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 14.5,
    fontWeight: FontWeight.w400,
    height: 1.45,
    letterSpacing: 0.1,
  ),
  bodySmall: VuseType.meta,
  labelLarge: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.1,
  ),
  labelMedium: VuseType.sectionLabel,
  labelSmall: TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.4,
  ),
);

enum FindingKind { matches, revisit, unverified }

FindingKind findingKindFor(Object? assessmentKind) => switch (assessmentKind) {
  'correct' => FindingKind.matches,
  'revise' => FindingKind.revisit,
  _ => FindingKind.unverified,
};

String findingKindLabel(AppLocalizations l10n, FindingKind kind) =>
    switch (kind) {
      FindingKind.matches => l10n.designKindMatches,
      FindingKind.revisit => l10n.designKindWorthALook,
      FindingKind.unverified => l10n.findingUnverified,
    };

const loopStepCount = 7;

List<String> loopStepLabels(AppLocalizations l10n) => [
  l10n.stepRead,
  l10n.stepExplain,
  l10n.designStepCheck,
  l10n.designStepQuestion,
  l10n.designStepRevise,
  l10n.progressApply,
  l10n.designStepRevisit,
];

int _reached(AttemptKind kind) => switch (kind) {
  AttemptKind.explanation => 2,
  AttemptKind.followUp => 3,
  AttemptKind.revision => 4,
  AttemptKind.transfer => 5,
  AttemptKind.delayedReview => 6,
};

int loopStepFor(LearningSession session) {
  final last = session.attempts.lastOrNull;
  return switch (session.stage) {
    SessionStage.explaining =>
      session.draft.trim().isEmpty && session.attempts.isEmpty ? 0 : 1,
    SessionStage.awaitingFeedback ||
    SessionStage.feedback ||
    SessionStage.saved => last == null ? 1 : _reached(last.kind),
    SessionStage.followUp => 3,
    SessionStage.revision => 4,
    SessionStage.transfer => 5,
    SessionStage.reviewDue => 6,
    SessionStage.complete =>
      last == null ? 0 : math.min(_reached(last.kind) + 1, 6),
  };
}

double loopProgressFor(LearningSession session) {
  var done = switch (session.stage) {
    SessionStage.complete || SessionStage.reviewDue => 0,
    _ => loopStepFor(session) + (session.atResult ? 1 : 0),
  };
  final attempts = session.attempts;
  for (var i = 0; i < attempts.length; i++) {
    final pending =
        i == attempts.length - 1 &&
        session.stage == SessionStage.awaitingFeedback;
    done = math.max(done, _reached(attempts[i].kind) + (pending ? 0 : 1));
  }
  return math.min(done, loopStepCount) / loopStepCount;
}

GlyphShape materialShapeFor(LearningSession session) {
  var hash = 0x811c9dc5;
  for (final unit in session.id.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return GlyphShape.values[hash % GlyphShape.values.length];
}

List<String> sentenceParts(String text, String variable) {
  final at = variable.isEmpty ? -1 : text.indexOf(variable);
  if (at < 0) return [text];
  return [
    text.substring(0, at),
    variable,
    text.substring(at + variable.length),
  ];
}

class VuseAccents extends ThemeExtension<VuseAccents> {
  const VuseAccents({
    required this.lit,
    required this.onLit,
    required this.onLitMuted,
    required this.litAction,
    required this.onLitAction,
    required this.emphasis,
    required this.onEmphasis,
    required this.recording,
  });

  static VuseAccents get standard => forPalette(VuseColors.current);

  static VuseAccents forPalette(VusePalette p) => VuseAccents(
    lit: p.lit,
    onLit: p.onLit,
    onLitMuted: p.onLitMuted,
    litAction: p.litAction,
    onLitAction: p.onLitAction,
    emphasis: p.emphasis,
    onEmphasis: p.onEmphasis,
    recording: p.recording,
  );

  final Color lit;
  final Color onLit;
  final Color onLitMuted;
  final Color litAction;
  final Color onLitAction;
  final Color emphasis;
  final Color onEmphasis;
  final Color recording;

  static VuseAccents of(BuildContext context) =>
      Theme.of(context).extension<VuseAccents>() ?? standard;

  @override
  VuseAccents copyWith({
    Color? lit,
    Color? onLit,
    Color? onLitMuted,
    Color? litAction,
    Color? onLitAction,
    Color? emphasis,
    Color? onEmphasis,
    Color? recording,
  }) => VuseAccents(
    lit: lit ?? this.lit,
    onLit: onLit ?? this.onLit,
    onLitMuted: onLitMuted ?? this.onLitMuted,
    litAction: litAction ?? this.litAction,
    onLitAction: onLitAction ?? this.onLitAction,
    emphasis: emphasis ?? this.emphasis,
    onEmphasis: onEmphasis ?? this.onEmphasis,
    recording: recording ?? this.recording,
  );

  @override
  VuseAccents lerp(covariant VuseAccents? other, double t) {
    if (other == null) return this;
    return VuseAccents(
      lit: Color.lerp(lit, other.lit, t)!,
      onLit: Color.lerp(onLit, other.onLit, t)!,
      onLitMuted: Color.lerp(onLitMuted, other.onLitMuted, t)!,
      litAction: Color.lerp(litAction, other.litAction, t)!,
      onLitAction: Color.lerp(onLitAction, other.onLitAction, t)!,
      emphasis: Color.lerp(emphasis, other.emphasis, t)!,
      onEmphasis: Color.lerp(onEmphasis, other.onEmphasis, t)!,
      recording: Color.lerp(recording, other.recording, t)!,
    );
  }
}

enum KindShape { circle, roundedSquare, dashedRing }

class FindingKindStyle {
  const FindingKindStyle({
    required this.color,
    required this.container,
    required this.onContainer,
    required this.shape,
  });

  final Color color;
  final Color container;
  final Color onContainer;
  final KindShape shape;

  Color tint([double alpha = 0.16]) => color.withValues(alpha: alpha);
}

class FindingKinds extends ThemeExtension<FindingKinds> {
  const FindingKinds({
    required this.matches,
    required this.revisit,
    required this.unverified,
    required this.onMark,
  });

  static FindingKinds get standard => forPalette(VuseColors.current);

  static FindingKinds forPalette(VusePalette p) => FindingKinds(
    matches: FindingKindStyle(
      color: p.matches,
      container: p.matchesContainer,
      onContainer: p.onMatchesContainer,
      shape: KindShape.circle,
    ),
    revisit: FindingKindStyle(
      color: p.revisit,
      container: p.revisitContainer,
      onContainer: p.onRevisitContainer,
      shape: KindShape.roundedSquare,
    ),
    unverified: FindingKindStyle(
      color: p.unverified,
      container: p.unverifiedContainer,
      onContainer: p.onUnverifiedContainer,
      shape: KindShape.dashedRing,
    ),
    onMark: p.onKind,
  );

  final FindingKindStyle matches;
  final FindingKindStyle revisit;
  final FindingKindStyle unverified;
  final Color onMark;

  FindingKindStyle of(FindingKind kind) => switch (kind) {
    FindingKind.matches => matches,
    FindingKind.revisit => revisit,
    FindingKind.unverified => unverified,
  };

  static FindingKinds from(BuildContext context) =>
      Theme.of(context).extension<FindingKinds>() ?? standard;

  @override
  FindingKinds copyWith({
    FindingKindStyle? matches,
    FindingKindStyle? revisit,
    FindingKindStyle? unverified,
    Color? onMark,
  }) => FindingKinds(
    matches: matches ?? this.matches,
    revisit: revisit ?? this.revisit,
    unverified: unverified ?? this.unverified,
    onMark: onMark ?? this.onMark,
  );

  @override
  FindingKinds lerp(covariant FindingKinds? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

ThemeData vuseDarkTheme() => vusePaletteTheme(VusePalette.dark);

ThemeData vusePaletteTheme(VusePalette p) {
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    secondary: p.secondary,
    onSecondary: p.onSecondary,
    secondaryContainer: p.secondaryContainer,
    onSecondaryContainer: p.onSecondaryContainer,
    tertiary: p.tertiary,
    onTertiary: p.onTertiary,
    tertiaryContainer: p.tertiaryContainer,
    onTertiaryContainer: p.onTertiaryContainer,
    error: p.error,
    onError: p.onError,
    errorContainer: p.errorContainer,
    onErrorContainer: p.onErrorContainer,
    surface: p.surface,
    onSurface: p.onSurface,
    onSurfaceVariant: p.onSurfaceVariant,
    surfaceDim: p.surfaceContainerLowest,
    surfaceBright: p.surfaceBright,
    surfaceContainerLowest: p.surfaceContainerLowest,
    surfaceContainerLow: p.surfaceContainerLow,
    surfaceContainer: p.surfaceContainer,
    surfaceContainerHigh: p.surfaceContainerHigh,
    surfaceContainerHighest: p.surfaceContainerHighest,
    outline: p.outline,
    outlineVariant: p.outlineVariant,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: p.onSurface,
    onInverseSurface: p.surfaceContainer,
    inversePrimary: p.inversePrimary,
    surfaceTint: p.primary,
  );
  final text = vuseTextTheme.apply(
    bodyColor: p.onSurface,
    displayColor: p.onSurface,
  );
  const sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(VuseRadius.container),
    ),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: VuseType.sans,
    textTheme: text,
    scaffoldBackgroundColor: p.surface,
    canvasColor: p.surface,
    extensions: [VuseAccents.forPalette(p), FindingKinds.forPalette(p)],
    appBarTheme: AppBarTheme(
      backgroundColor: p.surface,
      foregroundColor: p.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleMedium,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      elevation: 0,
      backgroundColor: p.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: VuseType.sans,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? p.onSurface
              : p.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? p.onSecondaryContainer
              : p.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.surfaceContainerHighest,
      foregroundColor: p.primary,
      elevation: 3,
      highlightElevation: 3,
      extendedSizeConstraints: const BoxConstraints.tightFor(height: 56),
      extendedPadding: const EdgeInsets.only(left: 16, right: 20),
      extendedIconLabelSpacing: 12,
      extendedTextStyle: const TextStyle(
        fontFamily: VuseType.sans,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 54),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.primary,
        side: BorderSide(color: p.outline),
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.primary,
        textStyle: text.labelLarge,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: p.onSurface,
        minimumSize: const Size(48, 48),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(VuseRadius.card),
      ),
      contentPadding: const EdgeInsets.all(20),
      alignLabelWithHint: true,
    ),
    cardTheme: CardThemeData(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: p.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.container),
      ),
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: text.titleMedium,
      iconColor: p.onSurfaceVariant,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: p.outline,
      shape: sheetShape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.container),
      ),
      titleTextStyle: VuseType.screenTitle.copyWith(
        fontSize: 22,
        color: p.onSurface,
      ),
      contentTextStyle: text.bodyMedium!.copyWith(color: p.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(
      color: p.outlineVariant,
      thickness: 1,
      space: 1,
    ),
  );
}

class VuseNavigationBar extends StatelessWidget {
  const VuseNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: onDestinationSelected,
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.wb_twilight_outlined),
          selectedIcon: const Icon(Icons.wb_twilight),
          label: l10n.navToday,
        ),
        NavigationDestination(
          icon: const Icon(Icons.auto_stories_outlined),
          selectedIcon: const Icon(Icons.auto_stories),
          label: l10n.designNavLibrary,
        ),
        NavigationDestination(
          icon: const Icon(Icons.history),
          label: l10n.navHistory,
        ),
      ],
    );
  }
}

class LargeExtendedFab extends StatelessWidget {
  const LargeExtendedFab({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.add,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    onPressed: onPressed,
    icon: Icon(icon, size: 24),
    label: Text(label),
  );
}

class InsetEndFloatFabLocation extends StandardFabLocation
    with FabFloatOffsetY {
  const InsetEndFloatFabLocation([this.margin = 12]);

  final double margin;

  @override
  double getOffsetX(
    ScaffoldPrelayoutGeometry scaffoldGeometry,
    double adjustment,
  ) => switch (scaffoldGeometry.textDirection) {
    TextDirection.rtl => scaffoldGeometry.minInsets.left + margin,
    TextDirection.ltr =>
      scaffoldGeometry.scaffoldSize.width -
          scaffoldGeometry.minInsets.right -
          margin -
          scaffoldGeometry.floatingActionButtonSize.width,
  };
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color, this.trailing});

  final String text;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: VuseType.sectionLabel.copyWith(
        color: color ?? VuseColors.onSurfaceVariant,
      ),
    );
    if (trailing == null) return label;
    return Row(
      children: [
        Expanded(child: label),
        trailing!,
      ],
    );
  }
}

class ContentSentence extends StatelessWidget {
  const ContentSentence(
    this.parts, {
    super.key,
    this.style = VuseType.contentSentence,
    Color? color,
    Color? variableColor,
    this.textAlign = TextAlign.start,
  }) : _colorSet = color,
       _variableColorSet = variableColor;

  final List<String> parts;
  final TextStyle style;
  final Color? _colorSet;
  Color get color => _colorSet ?? VuseColors.onSurface;
  final Color? _variableColorSet;
  Color get variableColor => _variableColorSet ?? VuseColors.primary;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: style.copyWith(color: color),
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isEven
                ? const TextStyle(fontStyle: FontStyle.italic)
                : TextStyle(
                    fontWeight: FontWeight.w700,
                    fontStyle: FontStyle.normal,
                    color: variableColor,
                  ),
          ),
      ],
    ),
    textAlign: textAlign,
  );
}

enum GlyphShape { cookie, clover, softSquare, flower, sunny }

Path glyphPath(GlyphShape shape, Rect rect, {double start = -math.pi / 2}) =>
    radialPath((t) => glyphRadius(shape, t), rect, start: start);

Path radialPath(
  double Function(double t) radius,
  Rect rect, {
  double start = -math.pi / 2,
  int steps = 720,
}) {
  final center = rect.center;
  final outer = rect.shortestSide / 2;
  final path = Path();
  for (var i = 0; i <= steps; i++) {
    final t = i / steps * 2 * math.pi + start;
    final r = outer * radius(t);
    final point = center + Offset(math.cos(t) * r, math.sin(t) * r);
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  return path..close();
}

double glyphRadius(GlyphShape shape, double t) {
  double lobes(
    double t,
    int count,
    double depth,
    double sharpness, [
    double phase = 0,
  ]) =>
      1 - depth * math.pow(math.sin(count * (t - phase) / 2).abs(), sharpness);
  double scallops(double t, int count, double depth) =>
      1 -
      depth +
      depth * math.pow(math.cos(count * (t + math.pi / 2) / 2).abs(), 1.7);
  double petals(
    double t,
    int count,
    double distance,
    double radius, {
    double phase = 0,
    double core = 0,
  }) {
    var reach = core;
    for (var k = 0; k < count; k++) {
      final angle = phase + k * 2 * math.pi / count;
      final along = distance * math.cos(t - angle);
      final disc = radius * radius - distance * distance + along * along;
      if (disc >= 0) reach = math.max(reach, along + math.sqrt(disc));
    }
    return reach;
  }

  return switch (shape) {
    GlyphShape.cookie => scallops(t, 9, 0.075),
    GlyphShape.clover => petals(t, 4, 0.5, 0.5, phase: math.pi / 4),
    GlyphShape.flower => petals(
      t,
      5,
      0.64,
      0.36,
      phase: -math.pi / 2,
      core: 0.35,
    ),
    GlyphShape.softSquare =>
      0.97 /
          math.pow(
            math.pow(math.cos(t).abs(), 5) + math.pow(math.sin(t).abs(), 5),
            0.2,
          ),
    GlyphShape.sunny => lobes(t, 8, 0.12, 1.2),
  };
}

class MaterialGlyph extends StatelessWidget {
  const MaterialGlyph({
    super.key,
    required this.shape,
    this.size = 40,
    this.progress = 0,
    Color? color,
    this.trackColor,
    this.bodyColor,
    this.strokeWidth,
    this.start = -math.pi / 2,
  }) : _colorSet = color;

  final GlyphShape shape;
  final double size;
  final double progress;
  final Color? _colorSet;
  Color get color => _colorSet ?? VuseColors.primary;
  final Color? trackColor;
  final Color? bodyColor;
  final double? strokeWidth;
  final double start;

  @override
  Widget build(BuildContext context) {
    final onLight = color.computeLuminance() < 0.2;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _GlyphPainter(
          shape: shape,
          progress: progress,
          color: color,
          track:
              trackColor ??
              (onLight
                  ? color.withValues(alpha: 0.3)
                  : VuseColors.outlineVariant),
          body:
              bodyColor ??
              (onLight
                  ? color.withValues(alpha: 0.14)
                  : VuseColors.surfaceContainerHighest),
          stroke: strokeWidth ?? (size < 28 ? 2.0 : 3.0),
          start: start,
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter({
    required this.shape,
    required this.progress,
    required this.color,
    required this.track,
    required this.body,
    required this.stroke,
    required this.start,
  });

  final GlyphShape shape;
  final double progress;
  final Color color;
  final Color track;
  final Color body;
  final double stroke;
  final double start;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final path = glyphPath(shape, rect, start: start);
    canvas.drawPath(path, Paint()..color = body);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, line..color = track);
    final done = progress.clamp(0.0, 1.0);
    if (done <= 0) return;
    if (done >= 1) {
      canvas.drawPath(path, line..color = color);
      return;
    }
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * done),
      line..color = color,
    );
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.shape != shape ||
      old.progress != progress ||
      old.color != color ||
      old.track != track ||
      old.body != body ||
      old.stroke != stroke ||
      old.start != start;
}

Path dashPath(Path source, {double dash = 4, double gap = 3}) {
  final out = Path();
  for (final metric in source.computeMetrics()) {
    var distance = 0.0;
    while (distance < metric.length) {
      final end = math.min(distance + dash, metric.length);
      out.addPath(metric.extractPath(distance, end), Offset.zero);
      distance += dash + gap;
    }
  }
  return out;
}

void paintKindMark(
  Canvas canvas,
  Rect rect,
  FindingKindStyle style, {
  int? number,
  Color? numberColor,
}) {
  numberColor ??= VuseColors.onKind;
  final side = rect.shortestSide;
  final box = Rect.fromCenter(center: rect.center, width: side, height: side);
  switch (style.shape) {
    case KindShape.circle:
      canvas.drawCircle(box.center, side / 2, Paint()..color = style.color);
    case KindShape.roundedSquare:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          box.deflate(side * 0.04),
          Radius.circular(side * 0.3),
        ),
        Paint()..color = style.color,
      );
    case KindShape.dashedRing:
      final ring = Path()
        ..addOval(Rect.fromCircle(center: box.center, radius: side / 2 - 1));
      canvas.drawPath(
        dashPath(ring, dash: side * 0.14, gap: side * 0.1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, side / 12)
          ..color = style.color,
      );
  }
  if (number == null) return;
  final painter = TextPainter(
    text: TextSpan(
      text: '$number',
      style: TextStyle(
        fontFamily: VuseType.sans,
        fontSize: side * 0.56,
        height: 1,
        fontWeight: FontWeight.w700,
        color: style.shape == KindShape.dashedRing ? style.color : numberColor,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(
    canvas,
    box.center - Offset(painter.width / 2, painter.height / 2),
  );
  painter.dispose();
}

class KindMark extends StatelessWidget {
  const KindMark(this.kind, {super.key, this.size = 16, this.number});

  final FindingKind kind;
  final double size;
  final int? number;

  @override
  Widget build(BuildContext context) {
    final kinds = FindingKinds.from(context);
    return Semantics(
      label: findingKindLabel(context.l10n, kind),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _KindMarkPainter(kinds.of(kind), number, kinds.onMark),
        ),
      ),
    );
  }
}

class _KindMarkPainter extends CustomPainter {
  _KindMarkPainter(this.style, this.number, this.onMark);

  final FindingKindStyle style;
  final int? number;
  final Color onMark;

  @override
  void paint(Canvas canvas, Size size) => paintKindMark(
    canvas,
    Offset.zero & size,
    style,
    number: number,
    numberColor: onMark,
  );

  @override
  bool shouldRepaint(_KindMarkPainter old) =>
      old.style != style || old.number != number || old.onMark != onMark;
}

class KindLabel extends StatelessWidget {
  const KindLabel(this.kind, {super.key, this.number, this.markSize = 22});

  final FindingKind kind;
  final int? number;
  final double markSize;

  @override
  Widget build(BuildContext context) {
    final style = FindingKinds.from(context).of(kind);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: KindMark(kind, size: markSize, number: number),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            findingKindLabel(context.l10n, kind),
            style: Theme.of(context).textTheme.titleSmall!
                .copyWith(color: style.color),
          ),
        ),
      ],
    );
  }
}

class LoopTrace extends StatelessWidget {
  const LoopTrace({
    super.key,
    required this.current,
    this.steps,
    Color? color,
    Color? background,
    this.height = 92,
    this.nowDetail,
    this.endLabel,
    this.mutedColor,
    this.inset = 20,
    this.curveHeight,
  }) : _colorSet = color,
       _backgroundSet = background;

  final int current;
  final List<String>? steps;
  final Color? _colorSet;
  Color get color => _colorSet ?? VuseColors.primary;
  final Color? _backgroundSet;
  Color get background => _backgroundSet ?? VuseColors.surface;
  final double height;
  final String? nowDetail;
  final String? endLabel;
  final Color? mutedColor;
  final double inset;
  final double? curveHeight;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = steps ?? loopStepLabels(l10n);
    final index = current.clamp(0, labels.length - 1);
    final end = endLabel ?? labels.last;
    final now = nowDetail == null
        ? labels[index]
        : '${labels[index]}, $nowDetail';
    return Semantics(
      label: l10n.designLoopSemantics(index + 1, labels.length, now, end),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _LoopTracePainter(
            current: index,
            steps: labels,
            color: color,
            muted: mutedColor ?? color.withValues(alpha: 0.62),
            background: background,
            nowDetail: nowDetail,
            endLabel: end,
            inset: inset,
            curveHeight: curveHeight ?? height,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          ),
        ),
      ),
    );
  }
}

class _LoopTracePainter extends CustomPainter {
  _LoopTracePainter({
    required this.current,
    required this.steps,
    required this.color,
    required this.muted,
    required this.background,
    required this.nowDetail,
    required this.endLabel,
    required this.inset,
    required this.curveHeight,
    required this.textDirection,
    required this.textScaler,
  });

  final int current;
  final List<String> steps;
  final Color color;
  final Color muted;
  final Color background;
  final String? nowDetail;
  final String endLabel;
  final double inset;
  final double curveHeight;
  final TextDirection textDirection;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final rtl = textDirection == TextDirection.rtl;
    const top = 16.0;
    final bottom = curveHeight - 6;
    double ease(double u) => 0.5 - 0.5 * math.cos(math.pi * u);
    double curveY(double x) =>
        bottom - (bottom - top) * ease((x / width).clamp(0.0, 1.0));
    Offset at(double x) => Offset(x, curveY(x));
    double nodeX(double t) => inset + (width - inset * 2) * t;

    final nowX = nodeX(steps.length < 2 ? 0 : current / (steps.length - 1));
    final endX = nodeX(1);
    final now = at(nowX);
    final end = at(endX);

    Path trace(double from, double to) {
      final path = Path()..moveTo(from, curveY(from));
      for (var x = from; x < to; x += 2) {
        path.lineTo(x, curveY(x));
      }
      return path..lineTo(to, curveY(to));
    }

    canvas.save();
    if (rtl) {
      canvas.translate(width, 0);
      canvas.scale(-1, 1);
    }
    final past = trace(0, nowX);
    final area = Path.from(past)
      ..lineTo(nowX, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, now.dy),
          Offset(0, size.height),
          [color.withValues(alpha: 0.12), color.withValues(alpha: 0)],
        ),
    );
    canvas.drawPath(
      dashPath(trace(nowX, width), dash: 6, gap: 5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.butt
        ..color = muted,
    );
    canvas.drawPath(
      past,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    canvas.drawCircle(end, 6, Paint()..color = background);
    canvas.drawCircle(
      end,
      5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    canvas.drawCircle(now, 15, Paint()..color = color.withValues(alpha: 0.16));
    canvas.drawCircle(now, 7, Paint()..color = color);
    canvas.restore();

    TextPainter text(List<TextSpan> spans) => TextPainter(
      text: TextSpan(
        style: const TextStyle(
          fontFamily: VuseType.sans,
          fontSize: 13,
          height: 1.25,
          letterSpacing: 0.1,
        ),
        children: spans,
      ),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    double place(double left, double textWidth) =>
        rtl ? width - left - textWidth : left;

    final nowText = text([
      TextSpan(
        text: steps[current],
        style: TextStyle(fontWeight: FontWeight.w600, color: color),
      ),
      if (nowDetail != null)
        TextSpan(
          text: ' · $nowDetail',
          style: TextStyle(fontWeight: FontWeight.w400, color: color),
        ),
    ]);
    final nowLeft = (now.dx - nowText.width + 20)
        .clamp(inset, math.max(inset, width - inset - nowText.width))
        .toDouble();
    nowText.paint(
      canvas,
      Offset(place(nowLeft, nowText.width), now.dy - 21 - nowText.height),
    );
    nowText.dispose();

    final endText = text([
      TextSpan(
        text: endLabel,
        style: TextStyle(fontWeight: FontWeight.w500, color: color),
      ),
    ]);
    endText.paint(
      canvas,
      Offset(place(end.dx + 5 - endText.width, endText.width), end.dy + 12),
    );
    endText.dispose();
  }

  @override
  bool shouldRepaint(_LoopTracePainter old) =>
      old.current != current ||
      old.color != color ||
      old.muted != muted ||
      old.background != background ||
      old.nowDetail != nowDetail ||
      old.endLabel != endLabel ||
      old.inset != inset ||
      old.curveHeight != curveHeight ||
      old.textDirection != textDirection ||
      old.textScaler != textScaler ||
      !_sameSteps(old.steps, steps);

  static bool _sameSteps(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

enum ButtonTone { tonal, emphasised, onLit }

class LButton extends StatelessWidget {
  const LButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = ButtonTone.tonal,
    this.height = 76,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ButtonTone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final accents = VuseAccents.of(context);
    final (background, foreground) = switch (tone) {
      ButtonTone.tonal => (
        VuseColors.surfaceContainerHigh,
        VuseColors.onSurface,
      ),
      ButtonTone.emphasised => (accents.emphasis, accents.onEmphasis),
      ButtonTone.onLit => (accents.litAction, accents.onLitAction),
    };
    final radius = tone == ButtonTone.emphasised
        ? VuseRadius.emphasised - 4
        : height / 2;
    return _VuseButton(
      label: label,
      icon: icon,
      onPressed: onPressed,
      background: background,
      foreground: foreground,
      height: height,
      radius: radius,
      textStyle: const TextStyle(
        fontFamily: VuseType.sans,
        fontSize: 17,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
      ),
      iconSize: 22,
    );
  }
}

class XLButton extends StatelessWidget {
  const XLButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 96,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final accents = VuseAccents.of(context);
    return _VuseButton(
      label: label,
      icon: icon,
      onPressed: onPressed,
      background: accents.emphasis,
      foreground: accents.onEmphasis,
      height: height,
      radius: VuseRadius.emphasised,
      textStyle: const TextStyle(
        fontFamily: VuseType.sans,
        fontSize: 20,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
      iconSize: 26,
    );
  }
}

class _VuseButton extends StatelessWidget {
  const _VuseButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.background,
    required this.foreground,
    required this.height,
    required this.radius,
    required this.textStyle,
    required this.iconSize,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final double height;
  final double radius;
  final TextStyle textStyle;
  final double iconSize;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      minimumSize: Size(height, height),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
      textStyle: textStyle,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: iconSize),
          const SizedBox(width: 12),
        ],
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}

class ProvenanceRow extends StatelessWidget {
  const ProvenanceRow({
    super.key,
    required this.label,
    this.detail,
    this.icon = Icons.fact_check_outlined,
    this.expanded = false,
    this.leading,
    this.onTap,
  });

  final InlineSpan label;
  final String? detail;
  final IconData icon;
  final bool expanded;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: VuseColors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 16,
              end: 12,
              top: 8,
              bottom: 8,
            ),
            child: Row(
              children: [
                leading ?? Icon(icon, size: 20, color: VuseColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    label,
                    style: text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    detail!,
                    style: text.bodySmall!.copyWith(
                      color: VuseColors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  color: VuseColors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DistributionBar extends StatelessWidget {
  const DistributionBar({super.key, required this.counts, this.height = 12});

  final Map<FindingKind, int> counts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final kinds = FindingKinds.from(context);
    final present = [
      for (final kind in FindingKind.values)
        if ((counts[kind] ?? 0) > 0) kind,
    ];
    return Semantics(
      label: [
        for (final kind in present)
          l10n.designKindCount(findingKindLabel(l10n, kind), counts[kind]!),
      ].join(', '),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < present.length; i++) ...[
            if (i != 0) const SizedBox(width: 4),
            Expanded(
              flex: counts[present[i]]!,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: height,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _SegmentPainter(kinds.of(present[i])),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        KindMark(present[i], size: 14),
                        const SizedBox(width: 8),
                        Text(
                          '${counts[present[i]]}',
                          style: TextStyle(
                            fontFamily: VuseType.sans,
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: VuseColors.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: Text(
                        findingKindLabel(l10n, present[i]),
                        style: VuseType.meta.copyWith(
                          color: VuseColors.onSurfaceVariant,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter(this.style);

  final FindingKindStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, radius);
    if (style.shape == KindShape.dashedRing) {
      final inner = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.75),
        radius,
      );
      canvas.drawRRect(inner, Paint()..color = style.tint(0.12));
      canvas.drawPath(
        dashPath(Path()..addRRect(inner), dash: 4, gap: 3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = style.color,
      );
      return;
    }
    canvas.drawRRect(rrect, Paint()..color = style.color);
  }

  @override
  bool shouldRepaint(_SegmentPainter old) => old.style != style;
}

enum InkMarkStyle { underline, band, dashedUnderline }

class InkMark {
  const InkMark({
    required this.start,
    required this.end,
    required this.color,
    required this.style,
  });

  final int start;
  final int end;
  final Color color;
  final InkMarkStyle style;
}

class InlineKindMarker {
  const InlineKindMarker({
    required this.offset,
    required this.kind,
    required this.number,
  });

  final int offset;
  final FindingKind kind;
  final int number;
}

class MarkedText extends StatefulWidget {
  const MarkedText({
    super.key,
    required this.text,
    this.style = VuseType.contentBody,
    this.marks = const [],
    this.markers = const [],
    this.markerSize = 20,
  });

  final String text;
  final TextStyle style;
  final List<InkMark> marks;
  final List<InlineKindMarker> markers;
  final double markerSize;

  @override
  State<MarkedText> createState() => _MarkedTextState();
}

class _MarkedTextState extends State<MarkedText> {
  TextPainter? _painter;

  @override
  void dispose() {
    _painter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kinds = FindingKinds.from(context);
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final text = widget.text;
    final markers = [...widget.markers]
      ..sort((a, b) => a.offset.compareTo(b.offset));
    final offsets = [
      for (final marker in markers) marker.offset.clamp(0, text.length),
    ];
    final spans = <InlineSpan>[];
    final slots = <int>[];
    var cursor = 0;
    for (final offset in offsets) {
      spans.add(TextSpan(text: text.substring(cursor, offset)));
      slots.add(offset + slots.length);
      spans.add(
        TextSpan(
          text: ' ',
          style: TextStyle(letterSpacing: widget.markerSize + 4),
        ),
      );
      cursor = offset;
    }
    spans.add(TextSpan(text: text.substring(cursor)));
    int composed(int offset, {required bool isEnd}) =>
        offset +
        offsets.where((at) => isEnd ? at < offset : at <= offset).length;
    final mapped = [
      for (final mark in widget.marks)
        if (mark.start.clamp(0, text.length) < mark.end.clamp(0, text.length))
          InkMark(
            start: composed(mark.start.clamp(0, text.length), isEnd: false),
            end: composed(mark.end.clamp(0, text.length), isEnd: true),
            color: mark.color,
            style: mark.style,
          ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedWidth;
        final painter = TextPainter(
          text: TextSpan(style: style, children: spans),
          textDirection: direction,
          textScaler: scaler,
        );
        if (bounded) {
          painter.layout(
            minWidth: constraints.maxWidth,
            maxWidth: constraints.maxWidth,
          );
        } else {
          painter.layout();
        }
        _painter?.dispose();
        _painter = painter;
        final width = bounded ? constraints.maxWidth : painter.width;
        return Semantics(
          label: text,
          child: CustomPaint(
            size: Size(width, painter.height),
            painter: _MarkedTextPainter(
              painter: painter,
              marks: mapped,
              markers: markers,
              slots: slots,
              markerSize: widget.markerSize,
              kinds: kinds,
              fontSize: scaler.scale(style.fontSize ?? 16),
            ),
          ),
        );
      },
    );
  }
}

class _MarkedTextPainter extends CustomPainter {
  _MarkedTextPainter({
    required this.painter,
    required this.marks,
    required this.markers,
    required this.slots,
    required this.markerSize,
    required this.kinds,
    required this.fontSize,
  });

  final TextPainter painter;
  final List<InkMark> marks;
  final List<InlineKindMarker> markers;
  final List<int> slots;
  final double markerSize;
  final FindingKinds kinds;
  final double fontSize;

  double _baseline(Rect line, List<ui.LineMetrics> metrics) {
    var best = metrics.first;
    for (final metric in metrics) {
      if ((metric.baseline - line.center.dy).abs() <
          (best.baseline - line.center.dy).abs()) {
        best = metric;
      }
    }
    return best.baseline;
  }

  List<Rect> _lines(InkMark mark) {
    final plain = painter.plainText;
    final lines = <Rect>[];
    for (final word in RegExp(
      r'\S+',
    ).allMatches(plain.substring(mark.start, mark.end))) {
      final boxes = painter.getBoxesForSelection(
        TextSelection(
          baseOffset: mark.start + word.start,
          extentOffset: mark.start + word.end,
        ),
      );
      for (final box in boxes) {
        final rect = box.toRect();
        final index = lines.indexWhere(
          (r) => (r.center.dy - rect.center.dy).abs() < 6,
        );
        if (index == -1) {
          lines.add(rect);
        } else {
          lines[index] = lines[index].expandToInclude(rect);
        }
      }
    }
    return lines;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = painter.computeLineMetrics();
    if (metrics.isEmpty) return;
    for (final mark in marks) {
      final lines = _lines(mark)..sort((a, b) => a.top.compareTo(b.top));
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        final baseline = _baseline(line, metrics);
        final under = baseline + 4;
        switch (mark.style) {
          case InkMarkStyle.band:
            const round = Radius.circular(4);
            final first = index == 0;
            final last = index == lines.length - 1;
            canvas.drawRRect(
              RRect.fromRectAndCorners(
                Rect.fromLTRB(
                  first ? line.left - 3 : line.left,
                  baseline - fontSize * 0.8 - 2,
                  last ? line.right + 3 : line.right + fontSize * 0.28,
                  baseline + fontSize * 0.24 + 2,
                ),
                topLeft: first ? round : Radius.zero,
                bottomLeft: first ? round : Radius.zero,
                topRight: last ? round : Radius.zero,
                bottomRight: last ? round : Radius.zero,
              ),
              Paint()..color = mark.color,
            );
          case InkMarkStyle.underline:
            canvas.drawLine(
              Offset(line.left, under),
              Offset(line.right, under),
              Paint()
                ..strokeWidth = 2
                ..strokeCap = StrokeCap.butt
                ..color = mark.color,
            );
          case InkMarkStyle.dashedUnderline:
            canvas.drawPath(
              dashPath(
                Path()
                  ..moveTo(line.left, under)
                  ..lineTo(line.right, under),
                dash: 4,
                gap: 3,
              ),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = mark.color,
            );
        }
      }
    }
    painter.paint(canvas, Offset.zero);
    for (var i = 0; i < markers.length; i++) {
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: slots[i], extentOffset: slots[i] + 1),
      );
      if (boxes.isEmpty) continue;
      final rect = boxes.first.toRect();
      paintKindMark(
        canvas,
        Rect.fromCenter(
          center: rect.center,
          width: markerSize,
          height: markerSize,
        ),
        kinds.of(markers[i].kind),
        number: markers[i].number,
        numberColor: kinds.onMark,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkedTextPainter old) => true;
}
