import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/backup_source.dart';
import 'package:vuse/data/session_store.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

import '../test/backup_fixtures.dart';

class FileBytesSource implements BackupSource {
  FileBytesSource(this.bytes);
  final List<int> bytes;
  @override
  Future<Backup?> choose() async => decodeBackup(bytes);
}

class NoChecks implements AssessmentService {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    calls++;
    throw const AssessmentFailure('unavailable');
  }
}

String canonicalAll(List<LearningSession> sessions) => canonicalJson([
  for (final session in [...sessions]..sort((a, b) => a.id.compareTo(b.id)))
    session.toJson(),
]);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final run = DateTime.now().microsecondsSinceEpoch;
  final names = <String>{};
  late List<int> exported;

  Future<SessionStore> openStore(String label) {
    final name = 'vuse-restore-test-$run-$label.db';
    names.add(name);
    return SessionStore.open(name: name);
  }

  setUpAll(() async {
    final origin = await openStore('origin');
    for (final session in representativeSessions()) {
      await origin.save(session);
    }
    await origin.saveSetting('gatewayToken', 'test-only-origin-code');
    await origin.saveSetting('apiBase', 'https://origin-service.test');
    final json = await origin.export();
    expect(json, isNot(contains('test-only-origin-code')));
    expect(json, isNot(contains('origin-service.test')));
    exported = utf8.encode(json);
    await origin.close();
  });

  tearDownAll(() async {
    final base = await getDatabasesPath();
    for (final name in names) {
      await deleteDatabase('$base/$name');
    }
  });

  testWidgets(
    'a backup restores into an empty database and survives reopening',
    (tester) async {
      final backup = decodeBackup(exported);
      var store = await openStore('fresh');
      expect(await store.all(), isEmpty);
      final preview = await store.planRestore(backup.sessions);
      expect(preview.added, hasLength(5));
      expect(await store.all(), isEmpty);
      final report = await store.restore(backup.sessions);
      expect(report.added, hasLength(5));
      await store.close();

      store = await openStore('fresh');
      final restored = await store.all();
      expect(canonicalAll(restored), canonicalAll(representativeSessions()));
      final byId = {for (final session in restored) session.id: session};
      expect(byId[fixtureExplaining().id]!.draft, fixtureExplaining().draft);
      expect(byId[fixturePending().id]!.stage, SessionStage.awaitingFeedback);
      expect(byId[fixtureChecked().id]!.stage, SessionStage.feedback);
      final followUp = byId[fixturePendingFollowUp().id]!;
      expect(followUp.stage, SessionStage.awaitingFeedback);
      expect(followUp.feedback, isNotNull);
      expect(followUp.attempts.last.feedback, isNull);
      expect(byId[fixtureReview().id]!.reviewAt, fixtureReview().reviewAt);
      expect(await store.setting('gatewayToken'), isNull);
      expect(await store.setting('apiBase'), isNull);

      final again = await store.restore(backup.sessions);
      expect(again.added, isEmpty);
      expect(again.identical, hasLength(5));
      expect(await store.all(), hasLength(5));
      await store.close();
    },
  );

  testWidgets('local sessions and settings survive and conflicts stay local', (
    tester,
  ) async {
    var store = await openStore('existing');
    final unrelated = fixtureBase('local-unrelated', title: 'Local only topic');
    final conflicting = fixtureExplaining().saveDraft(
      'A local draft that differs from the backup',
      fixtureAt(40),
    );
    await store.save(unrelated);
    await store.save(conflicting);
    await store.saveSetting('gatewayToken', 'test-only-local-code');
    await store.saveSetting('apiBase', 'https://local-service.test');

    final report = await store.restore(decodeBackup(exported).sessions);
    expect(report.added, hasLength(4));
    expect(report.conflicts.map((session) => session.id), [conflicting.id]);
    await store.close();

    store = await openStore('existing');
    expect(await store.all(), hasLength(6));
    expect(
      canonicalJson((await store.load(conflicting.id))!.toJson()),
      canonicalJson(conflicting.toJson()),
    );
    expect(
      canonicalJson((await store.load(unrelated.id))!.toJson()),
      canonicalJson(unrelated.toJson()),
    );
    expect(await store.setting('gatewayToken'), 'test-only-local-code');
    expect(await store.setting('apiBase'), 'https://local-service.test');
    await store.close();
  });

  testWidgets('a storage failure in the middle of a restore writes nothing', (
    tester,
  ) async {
    final store = await openStore('failing');
    final unrelated = fixtureBase('local-unrelated', title: 'Local only topic');
    await store.save(unrelated);
    await store.saveSetting('gatewayToken', 'test-only-local-code');
    final sessions = decodeBackup(exported).sessions;
    expect(sessions, hasLength(5));
    await store.database.execute(
      "CREATE TRIGGER fail_restore BEFORE INSERT ON sessions WHEN NEW.id = '${sessions.last.id}' BEGIN SELECT RAISE(ABORT, 'simulated storage failure'); END",
    );
    await expectLater(store.restore(sessions), throwsA(isA<Exception>()));
    expect((await store.all()).map((session) => session.id), [unrelated.id]);
    expect(await store.setting('gatewayToken'), 'test-only-local-code');

    await store.database.execute('DROP TRIGGER fail_restore');
    final report = await store.restore(sessions);
    expect(report.added, hasLength(5));
    expect(await store.all(), hasLength(6));
    await store.close();
  });

  testWidgets(
    'the restore screens write real SQLite and open a restored answer without checking it',
    (tester) async {
      final store = await openStore('ui');
      await store.saveSetting('gatewayToken', 'test-only-local-code');
      final checks = NoChecks();
      await tester.pumpWidget(
        VuseApp(
          language: ValueNotifier(const Locale('en')),
          theme: vuseTheme(Brightness.dark),
          home: VuseHome(
            store: store,
            assessmentService: checks,
            backupSource: FileBytesSource(exported),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore from a backup'));
      await tester.pumpAndSettle();
      expect(find.text('5 sessions to add'), findsOneWidget);
      expect(find.textContaining('already on this device'), findsNothing);
      expect(find.textContaining('kept as'), findsNothing);
      await tester.tap(find.text('Add 5 sessions'));
      await tester.pumpAndSettle();
      expect(find.text('Restored 5 sessions.'), findsOneWidget);
      await tester.tap(find.text('Show in History'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Pending follow-up'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Pending follow-up'));
      await tester.pumpAndSettle();
      expect(find.text('Try checking again'), findsOneWidget);
      expect(checks.calls, 0);
      await tester.tap(find.byTooltip('Save and go back'));
      await tester.pumpAndSettle();
      expect(await store.all(), hasLength(5));
      expect(await store.setting('gatewayToken'), 'test-only-local-code');
      await tester.pumpWidget(const SizedBox.shrink());
      await store.close();
    },
  );
}
