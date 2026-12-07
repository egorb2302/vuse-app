import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/learning_session.dart';
import 'backup.dart';
import 'topic_import.dart';

abstract interface class SessionRepository {
  Future<void> save(LearningSession session);
  Future<bool> update(LearningSession session);
  Future<LearningSession?> load(String id);
  Future<List<LearningSession>> all();
  Future<void> delete(String id);
  Future<void> deleteAll();
  Future<String> export();
  Future<RestoreReport> planRestore(List<LearningSession> sessions);
  Future<RestoreReport> restore(List<LearningSession> sessions);
  Future<String?> setting(String key);
  Future<void> saveSetting(String key, String value);
}

class SessionStore implements SessionRepository {
  SessionStore(this.database);

  final Database database;

  static Future<SessionStore> open({String name = 'vuse.db'}) async {
    final base = await getDatabasesPath();
    final database = await openDatabase(
      '$base/$name',
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE sessions (id TEXT PRIMARY KEY, updated_at TEXT NOT NULL, payload TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
      },
    );
    return SessionStore(database);
  }

  static Map<String, Object?> _row(LearningSession session) => {
    'id': session.id,
    'updated_at': session.updatedAt.toUtc().toIso8601String(),
    'payload': jsonEncode(session.toJson()),
  };

  @override
  Future<void> save(LearningSession session) async {
    await database.insert(
      'sessions',
      _row(session),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<bool> update(LearningSession session) async =>
      await database.update(
        'sessions',
        _row(session),
        where: 'id = ?',
        whereArgs: [session.id],
      ) >
      0;

  @override
  Future<LearningSession?> load(String id) async {
    final rows = await database.query(
      'sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LearningSession.fromJson(
      jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>,
    );
  }

  @override
  Future<List<LearningSession>> all() async {
    final rows = await database.query('sessions', orderBy: 'updated_at DESC');
    return rows
        .map(
          (row) => LearningSession.fromJson(
            jsonDecode(row['payload'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  @override
  Future<void> delete(String id) async {
    await database.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteAll() async {
    await database.delete('sessions');
  }

  @override
  Future<String> export() async => encodeBackup(
    await all(),
    DateTime.now().toUtc(),
    topics: await loadImportedTopics(this),
  );

  @override
  Future<RestoreReport> planRestore(List<LearningSession> sessions) =>
      _compare(database, sessions);

  @override
  Future<RestoreReport> restore(List<LearningSession> sessions) =>
      database.transaction((txn) async {
        final report = await _compare(txn, sessions);
        if (report.added.isNotEmpty) {
          final batch = txn.batch();
          for (final session in report.added) {
            batch.insert('sessions', _row(session));
          }
          await batch.commit(noResult: true);
        }
        return report;
      });

  static Future<RestoreReport> _compare(
    DatabaseExecutor db,
    List<LearningSession> sessions,
  ) async {
    final local = <String, String>{};
    for (var start = 0; start < sessions.length; start += 400) {
      final ids = sessions
          .skip(start)
          .take(400)
          .map((session) => session.id)
          .toList();
      final rows = await db.query(
        'sessions',
        columns: ['id', 'payload'],
        where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
        whereArgs: ids,
      );
      for (final row in rows) {
        local[row['id'] as String] = row['payload'] as String;
      }
    }
    return classifyRestore(sessions, local);
  }

  Future<void> close() => database.close();

  @override
  Future<String?> setting(String key) async {
    final rows = await database.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  @override
  Future<void> saveSetting(String key, String value) async {
    await database.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
