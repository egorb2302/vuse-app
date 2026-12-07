import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/material_screen.dart';
import 'package:vuse/ui/session_screen.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';
import 'return_fakes.dart';

final exportedAt = DateTime.utc(2026, 12, 6, 8);

Map<String, dynamic> jsonOf(LearningSession session) =>
    jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>;

List<int> fileOf(List<Map<String, dynamic>> sessions) => utf8.encode(
  jsonEncode({
    'schemaVersion': backupSchemaVersion,
    'product': 'vuse',
    'exportedAt': '2026-12-06T08:00:00.000Z',
    'sessions': sessions,
  }),
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> openScreen(WidgetTester tester, Widget screen) async {
  tall(tester);
  await tester.pumpWidget(returnApp(ReturnHost(screen)));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('audience and basedOn data', () {
    test('a session without the keys serializes exactly as before', () {
      final json = jsonOf(fixtureChecked());
      expect(json.containsKey('audience'), isFalse);
      expect(json.containsKey('basedOn'), isFalse);
      final plain = returnSession();
      expect(plain.toJson().keys, isNot(contains('audience')));
      expect(plain.toJson().keys, isNot(contains('basedOn')));
      expect(plain.setBeginner(true).toJson()['audience'], 'beginner');
      expect(
        plain
            .setBeginner(true)
            .setBeginner(false)
            .toJson()
            .containsKey('audience'),
        isFalse,
      );
    });

    test('toggling the audience keeps updatedAt and the rest', () {
      final session = returnSession(basedOn: 'parent');
      final toggled = session.setBeginner(true);
      expect(toggled.updatedAt, session.updatedAt);
      expect(toggled.basedOn, 'parent');
      expect(toggled.forBeginner, isTrue);
      final saved = toggled.saveDraft('text', DateTime.now());
      expect(saved.audience, 'beginner');
      expect(saved.basedOn, 'parent');
    });

    test('a backup round trip keeps both keys', () {
      final sessions = [
        fixtureChecked(),
        LearningSession.fromJson({
          ...jsonOf(fixtureBase('1762000000000010')),
          'audience': 'beginner',
          'basedOn': '1762000000000003',
        }),
      ];
      final backup = decodeBackup(
        utf8.encode(encodeBackup(sessions, exportedAt)),
      );
      expect(backup.sessions.last.audience, 'beginner');
      expect(backup.sessions.last.basedOn, '1762000000000003');
      expect(backup.sessions.first.audience, isNull);
      for (var i = 0; i < sessions.length; i++) {
        expect(
          canonicalJson(backup.sessions[i].toJson()),
          canonicalJson(sessions[i].toJson()),
        );
      }
    });

    test('a file without the keys still restores and stays equal', () {
      final original = fixtureChecked();
      final restored = decodeBackup(fileOf([jsonOf(original)])).sessions.single;
      expect(restored.audience, isNull);
      expect(restored.basedOn, isNull);
      expect(
        canonicalJson(restored.toJson()),
        canonicalJson(original.toJson()),
      );
      final nulls = decodeBackup(
        fileOf([
          {...jsonOf(original), 'audience': null, 'basedOn': null},
        ]),
      ).sessions.single;
      expect(canonicalJson(nulls.toJson()), canonicalJson(original.toJson()));
    });

    test('invalid values fail the whole file', () {
      final base = jsonOf(fixtureChecked());
      final bad = <Map<String, dynamic>>[
        {...base, 'audience': 'expert'},
        {...base, 'audience': ''},
        {...base, 'audience': 7},
        {...base, 'audience': true},
        {...base, 'basedOn': 7},
        {...base, 'basedOn': ''},
        {...base, 'basedOn': 'not valid!'},
        {...base, 'basedOn': 'x' * 65},
        {...base, 'basedOn': base['id']},
      ];
      for (final json in bad) {
        expect(
          () => decodeBackup(fileOf([json])),
          throwsA(
            isA<BackupException>().having(
              (error) => error.problem,
              'problem',
              BackupProblem.invalidSession,
            ),
          ),
          reason: '${json['audience']} ${json['basedOn']}',
        );
      }
    });
  });

  group('For a beginner', () {
    testWidgets('the chip toggles, shows the hint and is stored', (
      tester,
    ) async {
      final store = MemoryStore();
      final session = returnSession();
      store.sessions[session.id] = session;
      await openScreen(
        tester,
        SessionScreen(initialSession: session, store: store),
      );
      expect(find.text(en.audienceBeginner), findsOneWidget);
      expect(find.text(en.audienceBeginnerHint), findsNothing);
      await tester.tap(find.byKey(const Key('audience-chip')));
      await tester.pumpAndSettle();
      expect(find.text(en.audienceBeginnerHint), findsOneWidget);
      expect(store.sessions['one']!.audience, 'beginner');
      expect(store.sessions['one']!.updatedAt, session.updatedAt);
      await tester.tap(find.byKey(const Key('audience-chip')));
      await tester.pumpAndSettle();
      expect(find.text(en.audienceBeginnerHint), findsNothing);
      expect(store.sessions['one']!.audience, isNull);
      expect(jsonOf(store.sessions['one']!).containsKey('audience'), isFalse);
    });

    testWidgets('the check request carries audience only when set', (
      tester,
    ) async {
      final store = MemoryStore();
      final checker = AudienceChecker();
      final session = returnSession();
      store.sessions[session.id] = session;
      await openScreen(
        tester,
        SessionScreen(
          initialSession: session,
          store: store,
          assessmentService: checker,
        ),
      );
      await tester.tap(find.byKey(const Key('audience-chip')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('answer-field')),
        'nil means nothing failed',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(en.checkMyExplanation));
      await tester.pumpAndSettle();
      expect(checker.audiences, ['beginner']);
      expect(store.sessions['one']!.audience, 'beginner');
    });

    testWidgets('without the chip the request has no audience', (tester) async {
      final store = MemoryStore();
      final checker = AudienceChecker();
      final session = returnSession();
      store.sessions[session.id] = session;
      await openScreen(
        tester,
        SessionScreen(
          initialSession: session,
          store: store,
          assessmentService: checker,
        ),
      );
      await tester.enterText(
        find.byKey(const Key('answer-field')),
        'nil means nothing failed',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(en.checkMyExplanation));
      await tester.pumpAndSettle();
      expect(checker.audiences, [null]);
    });
  });

  group('new version of a material', () {
    Future<MemoryStore> openForm(
      WidgetTester tester,
      LearningSession parent,
    ) async {
      final store = MemoryStore();
      store.sessions[parent.id] = parent;
      await openScreen(tester, MaterialScreen(store: store, basedOn: parent));
      return store;
    }

    testWidgets('the form is prefilled and unchanged leaves quietly', (
      tester,
    ) async {
      final parent = returnSession(audience: 'beginner');
      await openForm(tester, parent);
      String text(int index) => tester
          .widget<TextField>(find.byType(TextField).at(index))
          .controller!
          .text;
      expect(text(0), returnSource);
      expect(text(1), 'Go errors');
      expect(text(2), parent.goal);
      expect(text(3), 'https://go.dev/ref/spec');
      expect(find.text(en.materialNewVersionNote), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(en.materialDiscardTitle), findsNothing);
      expect(find.byType(MaterialScreen), findsNothing);
    });

    testWidgets('a changed form asks before discarding', (tester) async {
      await openForm(tester, returnSession());
      await tester.enterText(find.byType(TextField).at(1), 'Go errors, again');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(en.materialDiscardTitle), findsOneWidget);
      expect(find.byType(MaterialScreen), findsOneWidget);
    });

    testWidgets('saving creates a linked session and leaves the old bytes', (
      tester,
    ) async {
      final parent = returnSession(audience: 'beginner');
      final store = await openForm(tester, parent);
      final before = store.payloads['one'];
      await tester.enterText(
        find.byType(TextField).at(0),
        '$returnSource A new sentence.',
      );
      await tester.pump();
      await tester.tap(find.text(en.startExplaining));
      await tester.pumpAndSettle();
      expect(store.sessions, hasLength(2));
      expect(store.payloads['one'], before);
      expect(store.sessions['one']!.source, returnSource);
      final created = store.sessions.values.firstWhere((s) => s.id != 'one');
      expect(created.basedOn, 'one');
      expect(created.audience, 'beginner');
      expect(created.attempts, isEmpty);
      expect(created.stage, SessionStage.explaining);
      expect(created.title, 'Go errors');
      expect(created.source, '$returnSource A new sentence.');
      expect(created.sourceUrl, 'https://go.dev/ref/spec');
    });

    testWidgets(
      'version links keep one screen per session and lose no answer',
      (tester) async {
        tall(tester);
        final store = MemoryStore();
        final parent = returnSession(title: 'Parent material');
        final child = returnSession(
          id: 'two',
          title: 'Child material',
          basedOn: 'one',
          now: parent.createdAt.add(const Duration(minutes: 5)),
        );
        store.sessions['one'] = parent;
        store.sessions['two'] = child;
        await tester.pumpWidget(
          returnApp(
            VuseHome(
              store: store,
              reminders: FakeReminders(),
              homeWidget: FakeWidget(),
              readAloud: FakeReadAloud(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(en.continueAction));
        await tester.pumpAndSettle();
        expect(find.text('Child material'), findsWidgets);
        await tester.tap(find.byKey(const Key('based-on-link')));
        await tester.pumpAndSettle();
        expect(find.byType(SessionScreen), findsOneWidget);
        expect(find.text('Parent material'), findsWidgets);
        await tester.tap(find.byKey(const Key('newer-version-link')));
        await tester.pumpAndSettle();
        expect(find.byType(SessionScreen), findsOneWidget);
        expect(find.text('Child material'), findsWidgets);
        await tester.enterText(find.byType(TextField).first, 'My own words.');
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text(en.sessionSaveWithoutCheck));
        await tester.pumpAndSettle();
        expect(store.sessions['two']!.attempts, hasLength(1));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(SessionScreen), findsNothing);
        expect(store.sessions['two']!.attempts, hasLength(1));
        expect(store.sessions['two']!.attempts.single.text, 'My own words.');
      },
    );

    testWidgets('the menu action leads to the new session from Today', (
      tester,
    ) async {
      tall(tester);
      final store = MemoryStore();
      final parent = returnSession();
      store.sessions[parent.id] = parent;
      await tester.pumpWidget(
        returnApp(
          VuseHome(
            store: store,
            reminders: FakeReminders(),
            homeWidget: FakeWidget(),
            readAloud: FakeReadAloud(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.continueAction));
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsOneWidget);
      await tester.tap(find.byTooltip(en.sessionMore));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.sessionNewVersion).last);
      await tester.pumpAndSettle();
      expect(find.byType(MaterialScreen), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), 'Go errors v2');
      await tester.tap(find.text(en.startExplaining));
      await tester.pumpAndSettle();
      expect(find.byType(MaterialScreen), findsNothing);
      expect(find.byType(SessionScreen), findsOneWidget);
      expect(store.sessions, hasLength(2));
      final created = store.sessions.values.firstWhere((s) => s.id != 'one');
      expect(created.title, 'Go errors v2');
      expect(find.byKey(const Key('based-on-link')), findsOneWidget);
      expect(find.text(en.sessionBasedOn), findsOneWidget);
    });

    testWidgets('link rows open the other version and hide when it is gone', (
      tester,
    ) async {
      final store = MemoryStore();
      final parent = returnSession(title: 'Parent material');
      final child = returnSession(
        id: 'two',
        title: 'Child material',
        basedOn: 'one',
        now: parent.createdAt.add(const Duration(minutes: 5)),
      );
      store.sessions['one'] = parent;
      store.sessions['two'] = child;
      await openScreen(
        tester,
        SessionScreen(initialSession: child, store: store),
      );
      expect(find.byKey(const Key('based-on-link')), findsOneWidget);
      expect(find.byKey(const Key('newer-version-link')), findsNothing);
      store.sessions.remove('one');
      await tester.tap(find.byKey(const Key('based-on-link')));
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsOneWidget);
      expect(find.text(en.libraryDeleted), findsOneWidget);
      expect(find.byKey(const Key('based-on-link')), findsNothing);
      expect(find.byKey(const Key('newer-version-link')), findsNothing);
    });

    testWidgets('a link leaves the screen with the other version', (
      tester,
    ) async {
      final store = MemoryStore();
      final parent = returnSession(title: 'Parent material');
      final child = returnSession(
        id: 'two',
        title: 'Child material',
        basedOn: 'one',
        now: parent.createdAt.add(const Duration(minutes: 5)),
      );
      store.sessions['one'] = parent;
      store.sessions['two'] = child;
      await openScreen(
        tester,
        SessionScreen(initialSession: parent, store: store),
      );
      expect(find.byKey(const Key('newer-version-link')), findsOneWidget);
      expect(find.byKey(const Key('based-on-link')), findsNothing);
      await tester.tap(find.byKey(const Key('newer-version-link')));
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });
}
