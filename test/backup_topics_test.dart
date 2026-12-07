import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/auto_backup.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/topic_import.dart';
import 'package:vuse/ui/restore_screen.dart';

import 'app_test.dart' show app, en;
import 'backup_fixtures.dart';
import 'fake_backup_target.dart';
import 'memory_store.dart';

const _membrane = ImportedTopic(
  title: 'Cell membrane',
  text:
      'The cell membrane separates the inside of a cell from its surroundings.',
  question: 'What does the membrane separate?',
  category: 'Biology',
);
const _mitosis = ImportedTopic(
  title: 'Mitosis',
  text: 'Mitosis splits copied chromosomes into two new nuclei.',
);

List<int> _file(Map<String, Object?> extra) => utf8.encode(
  jsonEncode({
    'schemaVersion': 2,
    'product': 'vuse',
    'exportedAt': '2026-12-07T08:00:00.000Z',
    'sessions': [],
    ...extra,
  }),
);

void main() {
  test('imported topics travel with a backup and survive decoding', () {
    final bytes = utf8.encode(
      encodeBackup(
        [fixtureBase('one')],
        DateTime.utc(2026, 12, 7),
        topics: const [_membrane, _mitosis],
      ),
    );
    final backup = decodeBackup(bytes);
    expect(backup.sessions.single.id, 'one');
    expect(backup.topics.map((t) => t.title), ['Cell membrane', 'Mitosis']);
    expect(backup.topics.first.question, _membrane.question);
    expect(backup.topics.first.category, 'Biology');
  });

  test('a backup without topics stays as before and older files restore', () {
    final text = encodeBackup([fixtureBase('one')], DateTime.utc(2026, 12, 7));
    expect(text, isNot(contains('importedTopics')));
    expect(decodeBackup(_file({})).topics, isEmpty);
  });

  test('broken topic entries are dropped without rejecting the sessions', () {
    final backup = decodeBackup(
      _file({
        'importedTopics': [
          _mitosis.toJson(),
          {'title': 'Too short', 'text': 'Tiny.'},
          'not a topic',
        ],
      }),
    );
    expect(backup.topics.map((t) => t.title), ['Mitosis']);
    expect(decodeBackup(_file({'importedTopics': 'nope'})).topics, isEmpty);
  });

  test('export and the automatic backup include imported topics', () async {
    final store = MemoryStore()
      ..sessions['one'] = fixtureBase('one')
      ..settings[importedTopicsSetting] = encodeImportedTopics(const [
        _membrane,
      ]);
    expect(
      decodeBackup(utf8.encode(await store.export())).topics.single.title,
      'Cell membrane',
    );
  });

  testWidgets('changing imported topics schedules an automatic backup', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget();
    final backup = testBackup(store, target);
    final repository = BackedUpRepository(store, backup);
    await backup.choose();
    expect(target.writes, hasLength(1));
    await saveImportedTopics(repository, const [_mitosis]);
    await tester.pump(const Duration(seconds: 20));
    expect(target.writes, hasLength(2));
    expect(decodeBackup(target.writes.last.$2).topics.single.title, 'Mitosis');
    backup.dispose();
  });

  testWidgets('a chosen backup file with topics missing here is not replaced', (
    tester,
  ) async {
    final store = MemoryStore();
    final target = FakeTarget()
      ..existing = utf8.encode(
        encodeBackup(const [], DateTime.utc(2026, 12, 7), topics: [_mitosis]),
      );
    final backup = testBackup(store, target);
    expect(await backup.choose(), AutoBackupProblem.unrestored);
    expect(target.writes, isEmpty);
    store.settings[importedTopicsSetting] = encodeImportedTopics(const [
      _mitosis,
    ]);
    expect(await backup.choose(), isNull);
    expect(target.writes, hasLength(1));
    backup.dispose();
  });

  testWidgets('restoring a file with only new topics adds them once', (
    tester,
  ) async {
    final store = MemoryStore()
      ..settings[importedTopicsSetting] = encodeImportedTopics(const [
        _membrane,
      ]);
    final file = decodeBackup(
      utf8.encode(
        encodeBackup(
          const [],
          DateTime.utc(2026, 12, 7),
          topics: const [_membrane, _mitosis],
        ),
      ),
    );
    final preview = await store.planRestore(file.sessions);
    RestoreReport? report;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                report = await Navigator.push<RestoreReport>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RestoreScreen(
                      store: store,
                      backup: file,
                      preview: preview,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(en.restoreTopicsToAdd(1)), findsOneWidget);
    await tester.tap(find.text(en.restoreAddTopics(1)));
    await tester.pumpAndSettle();
    expect(report?.topicsAdded, 1);
    expect(report?.added, isEmpty);
    expect(
      decodeImportedTopics(store.settings[importedTopicsSetting])
          .map((t) => t.title),
      ['Cell membrane', 'Mitosis'],
    );
  });
}
