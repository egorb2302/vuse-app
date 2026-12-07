import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/auto_backup.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/topics.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/restore_screen.dart';
import 'package:vuse/ui/session_screen.dart';

import 'backup_fixtures.dart';
import 'fake_backup_target.dart';
import 'memory_store.dart';
import 'settings_nav.dart';

Map<String, String> messages(String code) {
  final json = jsonDecode(
    File('lib/l10n/app_$code.arb').readAsStringSync(),
  ) as Map<String, dynamic>;
  return {
    for (final entry in json.entries)
      if (!entry.key.startsWith('@')) entry.key: entry.value as String,
  };
}

Set<String> placeholders(String message) {
  final names = <String>{};
  for (final match in RegExp(r'\{(\w+)[,}]').allMatches(message)) {
    names.add(match.group(1)!);
  }
  return names;
}

Set<String> declaredPlaceholders(String key, String message) {
  final json = jsonDecode(
    File('lib/l10n/app_en.arb').readAsStringSync(),
  ) as Map<String, dynamic>;
  final meta = json['@$key'];
  if (meta is Map && meta['placeholders'] is Map) {
    return (meta['placeholders'] as Map).keys.cast<String>().toSet();
  }
  return placeholders(message);
}

bool hasWords(String message) => RegExp(
  r'\p{L}',
  unicode: true,
).hasMatch(message.replaceAll(RegExp(r'\{\w+\}'), ''));

Widget localizedApp(
  Widget home, {
  required ValueNotifier<Locale> language,
  double scale = 1,
}) => VuseApp(
  language: language,
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

void main() {
  test('every language has the template keys and placeholders', () {
    final template = messages('en');
    expect(appLanguages.keys.toSet(), {
      for (final locale in AppLocalizations.supportedLocales)
        locale.languageCode,
    });
    for (final code in appLanguages.keys) {
      final translated = messages(code);
      expect(translated.keys.toSet(), template.keys.toSet(), reason: code);
      for (final key in template.keys) {
        expect(
          placeholders(translated[key]!),
          containsAll(declaredPlaceholders(key, template[key]!)),
          reason: '$code $key',
        );
        expect(translated[key]!.trim(), isNotEmpty, reason: '$code $key');
      }
      if (code != 'en') {
        final same = template.keys
            .where(
              (key) =>
                  translated[key] == template[key] && hasWords(template[key]!),
            )
            .toList();
        expect(same.length, lessThan(6), reason: '$code untranslated: $same');
      }
    }
  });

  test(
    'plural messages render for representative counts in every language',
    () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final count in [0, 1, 2, 3, 5, 11, 21, 101]) {
          for (final text in [
            l10n.restoreToAdd(count),
            l10n.restoreAdd(count),
            l10n.restoredAdded(count),
            l10n.restoreExported('Nov 5', count),
          ]) {
            expect(text, isNot(contains('{')), reason: locale.languageCode);
            expect(text.trim(), isNotEmpty, reason: locale.languageCode);
          }
        }
        expect(
          l10n.restoreToAdd(5),
          contains('5'),
          reason: locale.languageCode,
        );
      }
    },
  );

  test('prepared topics are complete, faithful in code and fit limits', () {
    final english = preparedTopicsFor('en');
    for (final code in appLanguages.keys) {
      final topics = preparedTopicsFor(code);
      expect(topics.map((topic) => topic.id), english.map((topic) => topic.id));
      expect(
        topics.map((topic) => topic.sourceUrl),
        english.map((topic) => topic.sourceUrl),
      );
      for (final topic in topics) {
        expect(topic.source.trim().length, inInclusiveRange(30, 12000));
        expect(topic.question.length, lessThanOrEqualTo(800));
        expect(topic.transferQuestion.length, lessThanOrEqualTo(800));
        expect(topic.title.trim(), isNotEmpty);
        expect(topic.sourceLabel, contains('vuse'), reason: code);
      }
      final go = topics.firstWhere((topic) => topic.id == 'go-nil');
      expect(
        go.source,
        contains('if err := app.Run(); err != nil { log.Fatal(err) }'),
        reason: code,
      );
      expect(go.transferQuestion, contains('err == nil'), reason: code);
      if (code != 'en') {
        expect(go.source, isNot(english.first.source), reason: code);
      }
    }
    final now = DateTime.utc(2026, 11, 5);
    final sessions = [
      for (final (index, topic)
          in appLanguages.keys.expand(preparedTopicsFor).indexed)
        LearningSession(
          id: 'topic-$index',
          title: topic.title,
          goal: topic.question,
          source: topic.source,
          sourceLabel: topic.sourceLabel,
          sourceUrl: topic.sourceUrl,
          transferQuestion: topic.transferQuestion,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    expect(
      decodeBackup(utf8.encode(encodeBackup(sessions, now))).sessions,
      hasLength(sessions.length),
    );
  });

  test('the delayed review prompt is stored in the chosen language', () {
    var session = fixtureReview();
    final later = session.reviewAt!.add(const Duration(minutes: 1));
    final russian = lookupAppLocalizations(const Locale('ru')).reviewQuestion;
    session = session
        .saveDraft('Ответ по памяти', later)
        .submitPractice(later, reviewQuestion: russian);
    expect(session.attempts.last.kind, AttemptKind.delayedReview);
    expect(session.attempts.last.prompt, russian);
    expect(russian, isNot(LearningSession.defaultReviewQuestion));
  });

  testWidgets('choosing a language translates the app at once and is saved', (
    tester,
  ) async {
    final store = MemoryStore();
    final language = ValueNotifier(const Locale('en'));
    await tester.pumpWidget(
      localizedApp(VuseHome(store: store), language: language),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await openSection(tester, 'appearance');
    await tester.scrollUntilVisible(
      find.text('English'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    final ru = lookupAppLocalizations(const Locale('ru'));
    expect(store.settings[languageSetting], 'ru');
    expect(language.value, const Locale('ru'));
    expect(find.text(ru.appearanceSection), findsOneWidget);
    expect(find.text('Русский'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(ru.settings), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.designNavLibrary));
    await tester.pumpAndSettle();
    expect(find.text(ru.libraryEmptyTitle), findsOneWidget);
    await tester.tap(find.text(ru.libraryBrowseCatalog));
    await tester.pumpAndSettle();
    expect(find.text(preparedTopicsFor('ru').first.title), findsOneWidget);
    expect(store.settings.keys, [languageSetting]);
  });

  test(
    'the language setting never enters an export or comes back on restore',
    () async {
      final store = MemoryStore()..settings[languageSetting] = 'ru';
      store.sessions[fixtureChecked().id] = fixtureChecked();
      final exported = jsonDecode(await store.export()) as Map<String, dynamic>;
      expect(exported.keys.toSet(), {
        'schemaVersion',
        'product',
        'exportedAt',
        'sessions',
      });
      final file = {
        ...exported,
        'settings': {languageSetting: 'ar'},
        languageSetting: 'ar',
      };
      final backup = decodeBackup(utf8.encode(jsonEncode(file)));
      await store.restore(backup.sessions);
      expect(store.settings, {languageSetting: 'ru'});
    },
  );

  testWidgets('switching language keeps an open session and its draft', (
    tester,
  ) async {
    final store = MemoryStore();
    final session = fixtureExplaining();
    store.sessions[session.id] = session;
    final language = ValueNotifier(const Locale('en'));
    await tester.pumpWidget(
      localizedApp(VuseHome(store: store), language: language),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text(session.draft), findsOneWidget);
    language.value = const Locale('de');
    await tester.pumpAndSettle();
    final de = lookupAppLocalizations(const Locale('de'));
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(find.text(session.draft), findsOneWidget);
    expect(find.byTooltip(de.saveAndGoBack), findsOneWidget);
    expect(find.text(de.stageExplaining), findsOneWidget);
    await tester.tap(find.byTooltip(de.saveAndGoBack));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(de.navToday),
      ),
      findsOneWidget,
    );
    expect(find.text(de.continueAction), findsOneWidget);
  });

  testWidgets('Arabic lays the app out right to left', (tester) async {
    final store = MemoryStore()
      ..sessions[fixtureChecked().id] = fixtureChecked();
    await tester.pumpWidget(
      localizedApp(
        VuseHome(store: store),
        language: ValueNotifier(const Locale('ar')),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(VuseHome));
    expect(Directionality.of(context), TextDirection.rtl);
    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(find.text(ar.continueAction), findsOneWidget);
    final brand = find.text('vuse');
    expect(brand, findsOneWidget);
    expect(tester.getRect(brand).right, greaterThan(400));
  });

  for (final code in appLanguages.keys) {
    testWidgets('$code fits a small screen with enlarged text', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final language = ValueNotifier(Locale(code));
      final store = MemoryStore();
      for (final session in representativeSessions()) {
        store.sessions[session.id] = session;
      }
      store.settings[autoBackupSetting] = jsonEncode({
        'uri': 'content://docs/backup-1',
        'name': 'vuse-backup-with-a-long-file-name.json',
        'place': 'Google Drive',
        'savedAt': '2026-11-05T09:41:00.000Z',
        'problem': 'lost',
        'failures': 0,
        'pending': false,
      });
      final automatic = testBackup(store, FakeTarget());
      addTearDown(automatic.dispose);
      await automatic.load();
      await tester.pumpWidget(
        localizedApp(
          VuseHome(
            store: BackedUpRepository(store, automatic),
            autoBackup: automatic,
          ),
          language: language,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(Locale(code));
      expect(find.text(l10n.autoBackupStopped), findsOneWidget);
      for (final tab in [
        l10n.designNavLibrary,
        l10n.navHistory,
        l10n.navToday,
      ]) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip(l10n.settings));
      await tester.pumpAndSettle();
      var sawBackup = false;
      for (final section in [
        'appearance',
        'reminders',
        'backup',
        'ai',
        'about',
      ]) {
        await openSection(tester, section);
        for (var step = 0; step < 8; step++) {
          sawBackup |= find.text(l10n.autoBackupLost).evaluate().isNotEmpty;
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -400),
          );
          await tester.pumpAndSettle();
        }
        await leaveSection(tester);
      }
      expect(sawBackup, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (final session in [
        fixtureExplaining(),
        fixturePending(),
        fixtureChecked(),
        fixtureReview(),
      ]) {
        await tester.pumpWidget(
          localizedApp(
            SessionScreen(initialSession: session, store: store),
            language: language,
            scale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
      }
      final backup = decodeBackup(
        utf8.encode(
          encodeBackup(representativeSessions(), DateTime.utc(2026, 11, 5)),
        ),
      );
      await tester.pumpWidget(
        localizedApp(
          RestoreScreen(
            store: store,
            backup: backup,
            preview: RestoreReport(
              added: backup.sessions.take(2).toList(),
              identical: backup.sessions.skip(2).take(2).toList(),
              conflicts: backup.sessions.skip(4).toList(),
            ),
          ),
          language: language,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.restoreAdd(2)), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
