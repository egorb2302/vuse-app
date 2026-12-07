import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/auto_backup.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

import 'backup_fixtures.dart';
import 'fake_backup_target.dart';
import 'memory_store.dart';
import 'settings_nav.dart';

final en = lookupAppLocalizations(const Locale('en'));

Widget app(Widget home) => VuseApp(
  language: ValueNotifier(const Locale('en')),
  theme: vuseTheme(Brightness.dark),
  home: home,
);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable).first;
  final hit = find.descendant(of: page, matching: finder);
  if (hit.evaluate().isEmpty) {
    tester.state<ScrollableState>(page).position.jumpTo(0);
    await tester.pump();
  }
  if (hit.evaluate().isEmpty) {
    await tester.scrollUntilVisible(hit, 200, scrollable: page);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, String text) async {
  await reveal(tester, find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
  await openSection(tester, 'backup');
}

Set<String> idsIn(Uint8List bytes) =>
    decodeBackup(bytes).sessions.map((session) => session.id).toSet();

Uint8List backupOf(List sessions) =>
    utf8.encode(encodeBackup(sessions.cast(), DateTime.utc(2026, 11, 4)));

void main() {
  testWidgets(
    'turning on asks for a file once and writes the whole library without settings',
    (tester) async {
      final store = MemoryStore()
        ..settings['apiBase'] = 'https://local-service.test'
        ..settings['gatewayToken'] = 'test-only-local-code';
      for (final session in representativeSessions()) {
        store.sessions[session.id] = session;
      }
      final target = FakeTarget();
      final backup = testBackup(
        store,
        target,
        now: () => DateTime.utc(2026, 11, 5, 9, 41),
      );
      await backup.load();
      await tester.pumpWidget(
        app(
          VuseHome(
            store: BackedUpRepository(store, backup),
            autoBackup: backup,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openSettings(tester);
      expect(find.text('vuse-backup.json'), findsNothing);
      await tapVisible(tester, en.autoBackupTurnOn);

      expect(target.creates, 1);
      expect(target.reads, 1);
      expect(target.writes, hasLength(1));
      final (uri, bytes) = target.writes.single;
      expect(uri, 'content://docs/backup-1');
      final text = utf8.decode(bytes);
      expect(text, isNot(contains('test-only-local-code')));
      expect(text, isNot(contains('local-service.test')));
      expect(text, isNot(contains(autoBackupSetting)));
      expect(idsIn(bytes), store.sessions.keys.toSet());
      expect(decodeBackup(bytes).exportedAt, DateTime.utc(2026, 11, 5, 9, 41));
      await reveal(tester, find.text('vuse-backup.json'));
      expect(find.textContaining('Drive · Last saved'), findsOneWidget);
      expect(savedState(store), {
        'uri': 'content://docs/backup-1',
        'name': 'vuse-backup.json',
        'place': 'Drive',
        'savedAt': '2026-11-05T09:41:00.000Z',
        'problem': null,
        'failures': 0,
        'pending': false,
      });
      expect(find.text(en.autoBackupTurnOn), findsNothing);
      backup.dispose();
    },
  );

  testWidgets(
    'an existing backup with sessions that are not on this phone is never overwritten',
    (tester) async {
      final store = MemoryStore()..sessions['local'] = fixtureBase('local');
      final target = FakeTarget()
        ..next = const BackupLocation(
          uri: 'content://docs/old-backup',
          name: 'vuse-backup.json',
          size: 4000,
        )
        ..existing = backupOf([fixtureBase('elsewhere')]);
      final backup = testBackup(store, target);
      await tester.pumpWidget(
        app(
          VuseHome(
            store: BackedUpRepository(store, backup),
            autoBackup: backup,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openSettings(tester);
      await tapVisible(tester, en.autoBackupTurnOn);
      expect(target.reads, 1);
      expect(target.writes, isEmpty);
      expect(target.released, ['content://docs/old-backup']);
      expect(backup.enabled, isFalse);
      expect(savedState(store), isNull);
      expect(find.text(en.autoBackupUnrestored), findsOneWidget);

      store.sessions['elsewhere'] = fixtureBase('elsewhere');
      await tapVisible(tester, en.autoBackupTurnOn);
      expect(backup.enabled, isTrue);
      expect(idsIn(target.writes.single.$2), {'local', 'elsewhere'});
      expect(find.text(en.autoBackupUnrestored), findsNothing);
      backup.dispose();
    },
  );

  testWidgets(
    'a newer copy of a session in the chosen file is protected, an older one is replaced',
    (tester) async {
      final older = fixtureBase('shared');
      final newer = older.saveDraft('A later draft', fixtureAt(30));
      final store = MemoryStore()..sessions['shared'] = older;
      final target = FakeTarget()
        ..next = const BackupLocation(uri: 'content://docs/file', name: 'f')
        ..existing = backupOf([newer]);
      final backup = testBackup(store, target);
      expect(await backup.choose(), AutoBackupProblem.diverged);
      expect(target.writes, isEmpty);

      store.sessions['shared'] = newer.saveDraft('Even later', fixtureAt(40));
      expect(await backup.choose(), isNull);
      expect(target.writes, hasLength(1));
      expect(
        decodeBackup(target.writes.single.$2).sessions.single.draft,
        'Even later',
      );
      backup.dispose();
    },
  );

  testWidgets(
    'a file with other content or that cannot be read is refused without writing',
    (tester) async {
      final store = MemoryStore()..sessions['local'] = fixtureBase('local');
      final target = FakeTarget()
        ..next = const BackupLocation(uri: 'content://docs/notes', name: 'n')
        ..existing = Uint8List.fromList(utf8.encode('my shopping list'));
      final backup = testBackup(store, target);
      expect(await backup.choose(), AutoBackupProblem.occupied);
      target.readProblem = AutoBackupProblem.unreadable;
      expect(await backup.choose(), AutoBackupProblem.unreadable);
      target
        ..readProblem = null
        ..existing = Uint8List(0)
        ..next = const BackupLocation(
          uri: 'content://docs/notes',
          name: 'n',
          size: 120,
        );
      expect(await backup.choose(), AutoBackupProblem.unreadable);
      target
        ..next = const BackupLocation(
          uri: 'content://docs/notes',
          name: 'n',
          size: 0,
        )
        ..readProblem = AutoBackupProblem.unreadable;
      expect(await backup.choose(), isNull);
      expect(target.writes, hasLength(1));
      expect(target.reads, 4);
      expect(target.released, [
        'content://docs/notes',
        'content://docs/notes',
        'content://docs/notes',
      ]);
      backup.dispose();
    },
  );

  testWidgets(
    'changes are written after a quiet pause, and at once when the app leaves the screen',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      expect(target.writes, hasLength(1));

      await repository.save(fixtureBase('first'));
      await tester.pump(const Duration(seconds: 10));
      await repository.save(fixtureBase('second'));
      await tester.pump(const Duration(seconds: 10));
      expect(target.writes, hasLength(1));
      expect(savedState(store)!['pending'], isTrue);
      await tester.pump(const Duration(seconds: 6));
      expect(target.writes, hasLength(2));
      expect(idsIn(target.writes.last.$2), {'first', 'second'});
      expect(savedState(store)!['pending'], isFalse);

      await tester.pumpWidget(
        app(VuseHome(store: repository, autoBackup: backup)),
      );
      await tester.pumpAndSettle();
      await repository.save(fixtureBase('third'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(target.writes, hasLength(3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 30));
      expect(target.writes, hasLength(3));

      await repository.save(fixtureBase('fourth'));
      await tester.pump(const Duration(milliseconds: 1100));
      expect(target.writes, hasLength(4));
      expect(idsIn(target.writes.last.$2), {
        'first',
        'second',
        'third',
        'fourth',
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      backup.dispose();
    },
  );

  testWidgets(
    'a lost file stops automatic backup until another file is chosen',
    (tester) async {
      final store = MemoryStore();
      store.sessions['local'] = fixtureBase('local');
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      target.writeProblem = AutoBackupProblem.lost;
      await repository.save(fixtureBase('next'));
      await tester.pump(const Duration(seconds: 16));
      expect(backup.problem, AutoBackupProblem.lost);
      expect(savedState(store)!['problem'], 'lost');

      target.writeProblem = null;
      await repository.save(fixtureBase('later'));
      await tester.pump(const Duration(seconds: 30));
      expect(target.writes, hasLength(1));

      await tester.pumpWidget(
        app(VuseHome(store: repository, autoBackup: backup)),
      );
      await tester.pumpAndSettle();
      expect(find.text(en.autoBackupStopped), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, en.settings));
      await tester.pumpAndSettle();
      await openSection(tester, 'backup');
      await reveal(tester, find.text(en.autoBackupLost));
      expect(find.text(en.autoBackupLost), findsOneWidget);

      target.next = const BackupLocation(
        uri: 'content://docs/backup-2',
        name: 'vuse-backup (1).json',
        size: 0,
      );
      await tapVisible(tester, en.autoBackupChange);
      expect(target.released, ['content://docs/backup-1']);
      expect(target.writes.last.$1, 'content://docs/backup-2');
      expect(idsIn(target.writes.last.$2), {'local', 'next', 'later'});
      expect(backup.problem, isNull);
      await reveal(tester, find.text('vuse-backup (1).json'));
      expect(find.text('vuse-backup (1).json'), findsOneWidget);
      expect(find.text(en.autoBackupLost), findsNothing);
      expect(savedState(store)!['uri'], 'content://docs/backup-2');

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(en.autoBackupStopped), findsNothing);
      backup.dispose();
    },
  );

  testWidgets('a write already scheduled does not run after the file is lost', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget();
    final backup = testBackup(store, target);
    final repository = BackedUpRepository(store, backup);
    await backup.choose();
    target
      ..gate = Completer<void>()
      ..writeProblem = AutoBackupProblem.lost;
    await repository.save(fixtureBase('first'));
    await tester.pump(const Duration(seconds: 16));
    expect(backup.writing, isTrue);
    await repository.save(fixtureBase('second'));
    target.gate!.complete();
    await tester.pump();
    expect(backup.problem, AutoBackupProblem.lost);
    target
      ..gate = null
      ..writeProblem = null;
    await tester.pump(const Duration(seconds: 30));
    expect(target.writes, hasLength(1));
    backup.dispose();
  });

  testWidgets(
    'failed writes are retried and repeated failures reach the Today notice',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      target.writeProblem = AutoBackupProblem.failed;
      await repository.save(fixtureBase('first'));
      await tester.pump(const Duration(seconds: 16));
      expect(backup.problem, AutoBackupProblem.failed);
      expect(backup.needsAttention, isFalse);

      target.writeProblem = null;
      backup.lifecycle(AppLifecycleState.hidden);
      await tester.pump();
      expect(backup.problem, isNull);
      expect(idsIn(target.writes.last.$2), {'first'});

      target.writeProblem = AutoBackupProblem.failed;
      for (var round = 0; round < autoBackupFailuresBeforeNotice; round++) {
        await repository.save(fixtureBase('again-$round'));
        await tester.pump(const Duration(seconds: 2));
      }
      expect(savedState(store)!['failures'], autoBackupFailuresBeforeNotice);
      expect(backup.needsAttention, isTrue);
      backup.lifecycle(AppLifecycleState.resumed);

      await tester.pumpWidget(
        app(VuseHome(store: repository, autoBackup: backup)),
      );
      await tester.pumpAndSettle();
      expect(find.text(en.autoBackupStopped), findsOneWidget);
      await openSettings(tester);
      await reveal(tester, find.text(en.autoBackupFailed));
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      target.writeProblem = null;
      await tapVisible(tester, en.autoBackupNow);
      expect(find.text(en.autoBackupFailed), findsNothing);
      expect(backup.needsAttention, isFalse);
      expect(savedState(store)!['failures'], 0);
      backup.dispose();
    },
  );

  testWidgets(
    'a write that never returns times out and keeps the controls usable',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(
        store,
        target,
        writeTimeout: const Duration(seconds: 5),
      );
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      target.gate = Completer<void>();
      await repository.save(fixtureBase('slow'));
      await tester.pumpWidget(
        app(VuseHome(store: repository, autoBackup: backup)),
      );
      await tester.pumpAndSettle();
      await openSettings(tester);
      await tester.pump(const Duration(seconds: 16));
      expect(backup.writing, isTrue);
      await reveal(tester, find.text(en.autoBackupTurnOff));
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, en.autoBackupTurnOff),
            )
            .onPressed,
        isNotNull,
      );
      await tester.pump(const Duration(seconds: 6));
      expect(backup.writing, isFalse);
      expect(backup.problem, AutoBackupProblem.failed);
      await tapVisible(tester, en.autoBackupTurnOff);
      expect(backup.enabled, isFalse);
      expect(target.released, ['content://docs/backup-1']);
      await reveal(tester, find.text(en.autoBackupOff));
      expect(find.text(en.autoBackupOff), findsOneWidget);
      backup.dispose();
    },
  );

  testWidgets('turning off releases the file and stops writing', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget();
    final backup = testBackup(store, target);
    final repository = BackedUpRepository(store, backup);
    await backup.choose();
    await tester.pumpWidget(
      app(VuseHome(store: repository, autoBackup: backup)),
    );
    await tester.pumpAndSettle();
    await openSettings(tester);
    await tapVisible(tester, en.autoBackupTurnOff);

    expect(target.released, ['content://docs/backup-1']);
    expect(store.settings[autoBackupSetting], '');
    expect(backup.enabled, isFalse);
    await reveal(tester, find.text(en.autoBackupOff));
    expect(find.text(en.autoBackupOff), findsOneWidget);
    await reveal(tester, find.text(en.autoBackupTurnOn));
    expect(find.text('vuse-backup.json'), findsNothing);
    await repository.save(fixtureBase('after'));
    await tester.pump(const Duration(seconds: 30));
    expect(target.writes, hasLength(1));
    backup.dispose();
  });

  testWidgets('a cancelled or unusable picker changes nothing', (tester) async {
    final store = MemoryStore();
    final target = FakeTarget()..next = null;
    final backup = testBackup(store, target);
    await tester.pumpWidget(
      app(
        VuseHome(store: BackedUpRepository(store, backup), autoBackup: backup),
      ),
    );
    await tester.pumpAndSettle();
    await openSettings(tester);
    await tapVisible(tester, en.autoBackupTurnOn);
    expect(target.creates, 1);
    expect(target.writes, isEmpty);
    expect(store.settings.containsKey(autoBackupSetting), isFalse);
    expect(find.text(en.autoBackupTurnOn), findsOneWidget);

    target.createProblem = AutoBackupProblem.unavailable;
    await tapVisible(tester, en.autoBackupTurnOn);
    expect(find.text(en.autoBackupUnavailable), findsOneWidget);
    expect(target.writes, isEmpty);
    expect(backup.enabled, isFalse);
    backup.dispose();
  });

  testWidgets(
    'a library that restore would reject is reported instead of written',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      await backup.choose();
      for (var index = 0; index <= backupMaxSessions; index++) {
        store.sessions['s$index'] = fixtureBase('s$index');
      }
      await backup.backUpNow();
      expect(backup.problem, AutoBackupProblem.tooLarge);
      expect(backup.needsAttention, isTrue);
      expect(target.writes, hasLength(1));
      backup.dispose();
    },
  );

  testWidgets(
    'on start, unsaved changes are written and an up-to-date backup is left alone',
    (tester) async {
      Future<(FakeTarget, AutoBackup)> start(
        Map<String, Object?> state, {
        MemoryStore? store,
      }) async {
        final library =
            store ?? (MemoryStore()..sessions['kept'] = fixtureBase('kept'));
        library.settings[autoBackupSetting] = jsonEncode({
          'uri': 'content://docs/backup-1',
          'name': 'vuse-backup.json',
          'place': '',
          'failures': 0,
          'pending': false,
          ...state,
        });
        final target = FakeTarget();
        final backup = testBackup(library, target);
        await backup.load();
        await tester.pump(const Duration(seconds: 30));
        return (target, backup);
      }

      final (fresh, current) = await start({
        'savedAt': '2026-11-02T00:00:00.000Z',
      });
      expect(current.enabled, isTrue);
      expect(current.location!.name, 'vuse-backup.json');
      expect(fresh.writes, isEmpty);

      final (stale, behind) = await start({
        'savedAt': '2026-10-31T00:00:00.000Z',
      });
      expect(stale.writes, hasLength(1));
      expect(behind.savedAt!.isAfter(DateTime.utc(2026, 11, 2)), isTrue);

      final (marked, _) = await start({
        'savedAt': '2026-11-02T00:00:00.000Z',
        'pending': true,
      });
      expect(marked.writes, hasLength(1));

      final (retried, _) = await start({
        'savedAt': '2026-11-02T00:00:00.000Z',
        'problem': 'failed',
        'failures': 1,
      });
      expect(retried.writes, hasLength(1));

      final (lost, stopped) = await start({
        'savedAt': '2026-10-31T00:00:00.000Z',
        'problem': 'lost',
      });
      expect(lost.writes, isEmpty);
      expect(stopped.needsAttention, isTrue);
      for (final backup in [current, behind, stopped]) {
        backup.dispose();
      }
    },
  );

  testWidgets(
    'restored sessions are marked for backup even if the app stops before writing',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      await backup.choose();
      final report = await BackedUpRepository(
        store,
        backup,
      ).restore(representativeSessions());
      expect(report.added, isNotEmpty);
      await tester.pump();
      expect(savedState(store)!['pending'], isTrue);
      backup.dispose();

      final restarted = FakeTarget();
      final again = testBackup(store, restarted);
      await again.load();
      await tester.pump(const Duration(seconds: 16));
      expect(idsIn(restarted.writes.single.$2), store.sessions.keys.toSet());
      final repeat = await BackedUpRepository(
        store,
        again,
      ).restore(representativeSessions());
      expect(repeat.added, isEmpty);
      await tester.pump(const Duration(seconds: 30));
      expect(restarted.writes, hasLength(1));
      again.dispose();
    },
  );

  testWidgets(
    'turning off survives a write that finishes while the setting is saved',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      target.gate = Completer<void>();
      await repository.save(fixtureBase('slow'));
      await tester.pump(const Duration(seconds: 16));
      expect(backup.writing, isTrue);
      store.settingGate = Completer<void>();
      final off = backup.turnOff();
      target.gate!.complete();
      await tester.pump();
      store.settingGate!.complete();
      store.settingGate = null;
      await off;
      await tester.pump();
      expect(store.settings[autoBackupSetting], '');
      final restarted = testBackup(store, FakeTarget());
      await restarted.load();
      expect(restarted.enabled, isFalse);
      backup.dispose();
      restarted.dispose();
    },
  );

  testWidgets('backup status and results are live regions for TalkBack', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget();
    final backup = testBackup(store, target);
    await backup.choose();
    await tester.pumpWidget(
      app(
        VuseHome(store: BackedUpRepository(store, backup), autoBackup: backup),
      ),
    );
    await tester.pumpAndSettle();
    await openSettings(tester);
    Finder liveAround(Finder child) => find.ancestor(
      of: child,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    await reveal(tester, find.text('vuse-backup.json'));
    expect(liveAround(find.text('vuse-backup.json')), findsOneWidget);
    await tapVisible(tester, en.autoBackupTurnOff);
    await reveal(tester, find.text(en.autoBackupOff));
    expect(liveAround(find.text(en.autoBackupOff)), findsOneWidget);
    backup.dispose();
  });

  testWidgets(
    'turning off while a write is running does not bring the old file back',
    (tester) async {
      final store = MemoryStore();
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      target.gate = Completer<void>();
      await repository.save(fixtureBase('slow'));
      await tester.pump(const Duration(seconds: 16));
      expect(backup.writing, isTrue);
      await backup.turnOff();
      expect(target.released, ['content://docs/backup-1']);
      target.gate!.complete();
      await tester.pump();
      expect(backup.enabled, isFalse);
      expect(backup.writing, isFalse);
      expect(backup.savedAt, isNull);
      expect(store.settings[autoBackupSetting], '');
      backup.dispose();
    },
  );

  testWidgets('deleting sessions rewrites the chosen backup file', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget();
    final backup = testBackup(store, target);
    final repository = BackedUpRepository(store, backup);
    await repository.save(fixtureBase('keep'));
    await repository.save(fixtureBase('drop'));
    await backup.choose();
    expect(idsIn(target.writes.last.$2), {'keep', 'drop'});

    await repository.delete('drop');
    await tester.pump(const Duration(seconds: 16));
    expect(idsIn(target.writes.last.$2), {'keep'});

    await repository.deleteAll();
    await tester.pump(const Duration(seconds: 16));
    expect(idsIn(target.writes.last.$2), isEmpty);
    expect(store.sessions, isEmpty);
    backup.dispose();
  });

  testWidgets(
    'deleting from a library too large to back up rewrites the file',
    (tester) async {
      final store = MemoryStore();
      for (var i = 0; i <= backupMaxSessions; i++) {
        store.sessions['s$i'] = fixtureBase('s$i');
      }
      final target = FakeTarget();
      final backup = testBackup(store, target);
      final repository = BackedUpRepository(store, backup);
      await backup.choose();
      await tester.pump();
      expect(backup.problem, AutoBackupProblem.tooLarge);
      expect(backup.stopped, isTrue);
      final before = target.writes.length;
      await repository.deleteAll();
      await tester.pump();
      await tester.pump();
      expect(target.writes.length, before + 1);
      expect(idsIn(target.writes.last.$2), isEmpty);
      expect(backup.problem, isNull);
      backup.dispose();
    },
  );
}
