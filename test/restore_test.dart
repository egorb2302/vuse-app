import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/backup_source.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';
import 'settings_nav.dart';

class FakeBackupSource implements BackupSource {
  List<int>? bytes;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<Backup?> choose() async {
    calls++;
    if (gate != null) await gate!.future;
    final picked = bytes;
    return picked == null ? null : decodeBackup(picked);
  }
}

class CountingChecker implements AssessmentService {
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

class CountingHttp extends HttpOverrides {
  int clients = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    throw StateError('Import must not open a network connection.');
  }
}

String snapshot(MemoryStore store) => canonicalJson({
  'sessions': {
    for (final entry in store.sessions.entries) entry.key: entry.value.toJson(),
  },
  'settings': store.settings,
});

final en = lookupAppLocalizations(const Locale('en'));

Widget app(Widget home, {double scale = 1}) => VuseApp(
  language: ValueNotifier(const Locale('en')),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

MemoryStore libraryWithLocalWork() {
  final store = MemoryStore();
  final unrelated = fixtureBase('local-unrelated', title: 'Local only topic');
  final conflicting = fixtureExplaining().saveDraft(
    'A local draft that differs from the backup',
    fixtureAt(40),
  );
  store.sessions[unrelated.id] = unrelated;
  store.sessions[conflicting.id] = conflicting;
  store.sessions[fixtureChecked().id] = fixtureChecked();
  store.settings['apiBase'] = 'https://local-service.test';
  store.settings['gatewayToken'] = 'test-only-local-code';
  return store;
}

List<int> backupBytes() => utf8.encode(
  encodeBackup(representativeSessions(), DateTime.utc(2026, 11, 5)),
);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable).first;
  final hit = find.descendant(of: page, matching: finder);
  if (hit.evaluate().isEmpty) {
    await tester.scrollUntilVisible(hit, 200, scrollable: page);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> openRestore(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
  await openSection(tester, 'backup');
  await reveal(tester, find.text('Restore from a backup'));
  await tester.tap(find.text('Restore from a backup'));
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, String text) async {
  if (find.text(text).evaluate().isEmpty) {
    await reveal(tester, find.text(text));
  } else {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cancelling the picker or the preview changes nothing', (
    tester,
  ) async {
    final http = CountingHttp();
    await HttpOverrides.runWithHttpOverrides(() async {
      final store = libraryWithLocalWork();
      final before = snapshot(store);
      final source = FakeBackupSource();
      final checker = CountingChecker();
      await tester.pumpWidget(
        app(
          VuseHome(
            store: store,
            healthFetch: (_) async => null,
            assessmentService: checker,
            backupSource: source,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openRestore(tester);
      expect(source.calls, 1);
      expect(find.text('Check before\nrestoring.'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('Nothing was changed'), findsNothing);
      expect(snapshot(store), before);

      source.bytes = backupBytes();
      await tester.tap(find.text('Restore from a backup'));
      await tester.pumpAndSettle();
      expect(find.text('Check before\nrestoring.'), findsOneWidget);
      expect(find.text('3 sessions to add'), findsOneWidget);
      expect(find.text('1 session already on this device'), findsOneWidget);
      expect(
        find.text('1 session kept as it is on this device'),
        findsOneWidget,
      );
      await tapVisible(tester, 'Cancel');
      expect(find.text('Check before\nrestoring.'), findsNothing);
      expect(store.restoreCalls, 0);
      expect(snapshot(store), before);
      expect(checker.calls, 0);
    }, http);
    expect(http.clients, 0);
  });

  testWidgets(
    'restore adds new sessions, keeps conflicts and opens a pending answer without checking it',
    (tester) async {
      final http = CountingHttp();
      await HttpOverrides.runWithHttpOverrides(() async {
        final store = libraryWithLocalWork();
        final localConflict = jsonEncode(
          store.sessions[fixtureExplaining().id]!.toJson(),
        );
        final source = FakeBackupSource()..bytes = backupBytes();
        final checker = CountingChecker();
        await tester.pumpWidget(
          app(
            VuseHome(
              store: store,
              healthFetch: (_) async => null,
              assessmentService: checker,
              backupSource: source,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRestore(tester);
        await tapVisible(tester, 'Add 3 sessions');
        expect(
          find.text(
            'Restored 3 sessions. 1 session already on this device. 1 session kept as it is on this device.',
          ),
          findsOneWidget,
        );
        expect(store.sessions, hasLength(6));
        expect(
          jsonEncode(store.sessions[fixtureExplaining().id]!.toJson()),
          localConflict,
        );
        expect(store.sessions['local-unrelated']!.title, 'Local only topic');
        expect(store.settings, {
          'apiBase': 'https://local-service.test',
          'gatewayToken': 'test-only-local-code',
        });
        for (final session in [
          fixturePending(),
          fixturePendingFollowUp(),
          fixtureReview(),
        ]) {
          expect(
            canonicalJson(store.sessions[session.id]!.toJson()),
            canonicalJson(session.toJson()),
          );
        }

        await tapVisible(tester, 'Show in History');
        expect(find.byTooltip(en.designHistoryPreviousMonth), findsOneWidget);
        await tapVisible(
          tester,
          en.designHistoryAnswered(fixturePendingFollowUp().title),
        );
        expect(find.text('Try checking again'), findsOneWidget);
        expect(
          find.text('A non-nil error describes the failure'),
          findsOneWidget,
        );
        expect(checker.calls, 0);
        await tester.tap(find.byTooltip('Save and go back'));
        await tester.pumpAndSettle();

        await openRestore(tester);
        expect(find.text('0 sessions to add'), findsOneWidget);
        expect(find.text('4 sessions already on this device'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Nothing new to add'),
              )
              .onPressed,
          isNull,
        );
        await tapVisible(tester, 'Close');
        expect(store.sessions, hasLength(6));
        expect(checker.calls, 0);
      }, http);
      expect(http.clients, 0);
    },
  );

  testWidgets(
    'invalid files and storage failures leave the library untouched',
    (tester) async {
      final store = libraryWithLocalWork();
      final before = snapshot(store);
      final source = FakeBackupSource()
        ..bytes = utf8.encode('{"product":"vuse"');
      await tester.pumpWidget(
        app(VuseHome(store: store, backupSource: source)),
      );
      await tester.pumpAndSettle();
      await openRestore(tester);
      expect(
        find.text(backupMessage(en, BackupProblem.damaged)),
        findsOneWidget,
      );
      expect(snapshot(store), before);

      source.bytes = utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'product': 'vuse',
          'exportedAt': '2026-11-05T00:00:00.000Z',
          'sessions': [
            fixtureChecked().toJson(),
            {...fixturePending().toJson(), 'stage': 'feedback'},
          ],
        }),
      );
      await tester.tap(find.text('Restore from a backup'));
      await tester.pumpAndSettle();
      expect(
        find.text(backupMessage(en, BackupProblem.invalidSession)),
        findsOneWidget,
      );
      expect(snapshot(store), before);

      source.bytes = backupBytes();
      store.failRestore = true;
      await tester.tap(find.text('Restore from a backup'));
      await tester.pumpAndSettle();
      await tapVisible(tester, 'Add 3 sessions');
      const failure =
          'Nothing was restored. Your library is unchanged. Try again.';
      await reveal(tester, find.text(failure));
      expect(find.text(failure), findsOneWidget);
      expect(find.text('Restore a backup'), findsOneWidget);
      expect(snapshot(store), before);

      store.failRestore = false;
      await tapVisible(tester, 'Add 3 sessions');
      expect(store.sessions, hasLength(6));
      expect(store.restoreCalls, 2);
    },
  );

  testWidgets('a fresh library preview shows only the sessions to add', (
    tester,
  ) async {
    final store = MemoryStore();
    final source = FakeBackupSource()..bytes = backupBytes();
    await tester.pumpWidget(app(VuseHome(store: store, backupSource: source)));
    await tester.pumpAndSettle();
    await openRestore(tester);
    expect(find.text('5 sessions to add'), findsOneWidget);
    expect(find.textContaining('already on this device'), findsNothing);
    expect(find.textContaining('kept as'), findsNothing);
    expect(find.text('Not restored from this backup'), findsNothing);
    await tapVisible(tester, 'Add 5 sessions');
    expect(find.text('Restored 5 sessions.'), findsOneWidget);
    expect(store.sessions, hasLength(5));
  });

  testWidgets('reading state, small screen and large text stay usable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = libraryWithLocalWork();
    final source = FakeBackupSource()
      ..bytes = backupBytes()
      ..gate = Completer<void>();
    await tester.pumpWidget(
      app(VuseHome(store: store, backupSource: source), scale: 2),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await openSection(tester, 'backup');
    await reveal(tester, find.text('Restore from a backup'));
    await tester.tap(find.text('Restore from a backup'));
    await tester.pump();
    expect(find.text('Reading the backup…'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('Reading the backup…'),
              matching: find.byWidgetPredicate(
                (widget) => widget is OutlinedButton,
              ),
            ),
          )
          .onPressed,
      isNull,
    );
    source.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Check before\nrestoring.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Not restored from this backup'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    final add = tester.getRect(find.text('Add 3 sessions'));
    expect(add.right, lessThanOrEqualTo(320));
    expect(add.bottom, lessThanOrEqualTo(640));
    await tester.tap(find.text('Add 3 sessions'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(store.sessions, hasLength(6));
    expect(find.text('Show in History'), findsOneWidget);
  });

  test('device source sends only a byte limit, treats cancel as no file and maps failures', () async {
    const channel = MethodChannel('dev.vuse.vuse/backup');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    expect(await const DeviceBackupSource().choose(), isNull);
    expect(calls.single.method, 'pick');
    expect(calls.single.arguments, {'maxBytes': backupMaxBytes});

    messenger.setMockMethodCallHandler(
      channel,
      (call) async => Uint8List.fromList(backupBytes()),
    );
    final backup = await const DeviceBackupSource().choose();
    expect(backup!.sessions.map((session) => session.stage), [
      SessionStage.explaining,
      SessionStage.awaitingFeedback,
      SessionStage.feedback,
      SessionStage.awaitingFeedback,
      SessionStage.reviewDue,
    ]);

    messenger.setMockMethodCallHandler(
      channel,
      (call) async => Uint8List.fromList(utf8.encode('[]')),
    );
    await expectLater(
      const DeviceBackupSource().choose(),
      throwsA(
        isA<BackupException>().having(
          (error) => error.problem,
          'problem',
          BackupProblem.notBackup,
        ),
      ),
    );
    for (final (code, problem) in [
      ('too_large', BackupProblem.tooLarge),
      ('unreadable', BackupProblem.unreadable),
      ('busy', BackupProblem.unreadable),
    ]) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: code),
      );
      await expectLater(
        const DeviceBackupSource().choose(),
        throwsA(
          isA<BackupException>().having(
            (error) => error.problem,
            'problem',
            problem,
          ),
        ),
      );
    }
  });
}
