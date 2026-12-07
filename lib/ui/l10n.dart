import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../data/account.dart';
import '../data/assessment_client.dart';
import '../data/auto_backup.dart';
import '../data/backup.dart';
import '../domain/learning_session.dart';
import '../l10n/app_localizations.dart';
import 'palette.dart';

export '../l10n/app_localizations.dart';

const appLanguages = <String, String>{
  'en': 'English',
  'ru': 'Русский',
  'es': 'Español',
  'pt': 'Português',
  'fr': 'Français',
  'de': 'Deutsch',
  'zh': '中文（简体）',
  'ja': '日本語',
  'hi': 'हिन्दी',
  'ar': 'العربية',
};

const languageSetting = 'language';
const themeSetting = 'theme';

ThemeMode themeModeFrom(String? value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String themeModeValue(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};

extension Localized on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  String get languageCode => Localizations.localeOf(this).languageCode;
}

class LanguageScope extends InheritedNotifier<ValueNotifier<Locale>> {
  const LanguageScope({
    super.key,
    required ValueNotifier<Locale> language,
    required super.child,
  }) : super(notifier: language);

  static ValueNotifier<Locale>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LanguageScope>()?.notifier;
}

class ThemeModeScope extends InheritedNotifier<ValueNotifier<ThemeMode>> {
  const ThemeModeScope({
    super.key,
    required ValueNotifier<ThemeMode> mode,
    required super.child,
  }) : super(notifier: mode);

  static ValueNotifier<ThemeMode>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ThemeModeScope>()?.notifier;
}

class PaletteSync extends StatelessWidget {
  const PaletteSync({super.key, required this.child});
  final Widget child;

  static void _rebuild(Element element) {
    element.markNeedsBuild();
    element.visitChildren(_rebuild);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? VusePalette.dark
        : VusePalette.light;
    if (!identical(VuseColors.current, palette)) {
      VuseColors.current = palette;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) _rebuild(context as Element);
      });
    }
    return child;
  }
}

class VuseApp extends StatelessWidget {
  const VuseApp({
    super.key,
    required this.language,
    required this.home,
    required this.theme,
    this.darkTheme,
    this.themeMode,
    this.builder,
  });
  final ValueNotifier<Locale> language;
  final Widget home;
  final ThemeData theme;
  final ThemeData? darkTheme;
  final ValueNotifier<ThemeMode>? themeMode;
  final TransitionBuilder? builder;

  @override
  Widget build(BuildContext context) {
    final mode = themeMode;
    if (mode == null) return _app(context, null);
    return ThemeModeScope(
      mode: mode,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: mode,
        builder: (context, value, _) => _app(context, value),
      ),
    );
  }

  Widget _app(BuildContext context, ThemeMode? mode) => LanguageScope(
    language: language,
    child: ValueListenableBuilder<Locale>(
      valueListenable: language,
      builder: (context, locale, _) => MaterialApp(
        title: 'vuse',
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: theme,
        darkTheme: darkTheme,
        themeMode:
            mode ?? (darkTheme == null ? ThemeMode.light : ThemeMode.dark),
        builder: (context, child) {
          final inner = builder?.call(context, child) ?? child!;
          return mode == null ? inner : PaletteSync(child: inner);
        },
        home: home,
      ),
    ),
  );
}

String shortDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatShortMonthDay(value.toLocal());

String shortDateTime(BuildContext context, DateTime value) =>
    DateFormat.MMMd(Localizations.localeOf(context).toString())
        .add_jm()
        .format(value.toLocal());

String signInMessage(AppLocalizations l10n, SignInProblem problem) =>
    switch (problem) {
      SignInProblem.noAccount => l10n.accountNoGoogle,
      SignInProblem.notConfigured => l10n.accountNotConfigured,
      SignInProblem.unavailable => l10n.accountUnavailable,
      SignInProblem.network => l10n.accountNetwork,
      SignInProblem.rejected => l10n.accountRejected,
      SignInProblem.serviceDown => l10n.accountServiceDown,
      SignInProblem.noService => l10n.errorNotConfigured,
      SignInProblem.failed => l10n.accountFailed,
    };

String autoBackupMessage(AppLocalizations l10n, AutoBackupProblem problem) =>
    switch (problem) {
      AutoBackupProblem.lost => l10n.autoBackupLost,
      AutoBackupProblem.failed => l10n.autoBackupFailed,
      AutoBackupProblem.tooLarge => l10n.autoBackupTooLarge,
      AutoBackupProblem.unavailable => l10n.autoBackupUnavailable,
      AutoBackupProblem.occupied => l10n.autoBackupOccupied,
      AutoBackupProblem.unrestored => l10n.autoBackupUnrestored,
      AutoBackupProblem.diverged => l10n.autoBackupDiverged,
      AutoBackupProblem.unreadable => l10n.autoBackupUnreadable,
    };

String stageLabel(AppLocalizations l10n, SessionStage stage) => switch (stage) {
  SessionStage.explaining => l10n.stageExplaining,
  SessionStage.awaitingFeedback => l10n.stageAwaitingFeedback,
  SessionStage.feedback => l10n.stageFeedback,
  SessionStage.followUp => l10n.stageFollowUp,
  SessionStage.revision => l10n.stageRevision,
  SessionStage.transfer => l10n.stageTransfer,
  SessionStage.reviewDue => l10n.stageReviewDue,
  SessionStage.saved => l10n.stageSaved,
  SessionStage.complete => l10n.stageComplete,
};

String attemptLabel(AppLocalizations l10n, AttemptKind kind) => switch (kind) {
  AttemptKind.explanation => l10n.attemptExplanation,
  AttemptKind.followUp => l10n.attemptFollowUp,
  AttemptKind.revision => l10n.attemptRevision,
  AttemptKind.transfer => l10n.attemptTransfer,
  AttemptKind.delayedReview => l10n.attemptDelayedReview,
};

String assessmentMessage(
  AppLocalizations l10n,
  AssessmentFailure failure, {
  bool signInAvailable = googleClientId != '',
}) => switch (failure.code) {
  'quota_exhausted' || 'local_quota_exhausted' => l10n.errorQuota,
  'invalid_assessment' ||
  'invalid_finding' ||
  'invalid_evidence' ||
  'invalid_follow_up' ||
  'provider_incomplete' => l10n.errorInvalidResponse,
  'not_configured' => l10n.errorNotConfigured,
  'unauthorized' || 'forbidden' || 'access_denied' => l10n.errorAccess,
  'signed_out' => signInAvailable ? l10n.errorSignedOut : l10n.errorAccess,
  'session_expired' => l10n.errorSignInAgain,
  'provider_busy' ||
  'free_model_unavailable' ||
  'model_unavailable' => l10n.errorBusy,
  'invalid_input' => l10n.errorInvalidInput,
  'request_timeout' => l10n.errorTimeout,
  'service_not_configured' || 'quota_unavailable' => l10n.errorServiceNotReady,
  _ => l10n.errorUnavailable,
};

String backupMessage(AppLocalizations l10n, BackupProblem problem) =>
    switch (problem) {
      BackupProblem.unreadable => l10n.backupUnreadable,
      BackupProblem.tooLarge => l10n.backupTooLarge,
      BackupProblem.notBackup => l10n.backupNotBackup,
      BackupProblem.newerVersion => l10n.backupNewerVersion,
      BackupProblem.damaged => l10n.backupDamaged,
      BackupProblem.tooManySessions => l10n.backupTooManySessions(
        backupMaxSessions,
      ),
      BackupProblem.duplicateSession => l10n.backupDuplicateSession,
      BackupProblem.invalidSession => l10n.backupInvalidSession,
    };
