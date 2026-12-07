import 'dart:async';
import 'dart:convert';

import 'package:vuse/data/backup.dart';
import 'package:vuse/data/topic_import.dart';
import 'package:vuse/data/session_store.dart';
import 'package:vuse/domain/learning_session.dart';

class MemoryStore implements SessionRepository {
  final sessions = <String, LearningSession>{};
  final settings = <String, String>{};
  bool failWrites = false;
  bool failRestore = false;
  int restoreCalls = 0;
  Completer<void>? writeGate;
  Completer<void>? settingGate;

  LearningSession _copy(LearningSession session) => LearningSession.fromJson(
    jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
  );

  Map<String, String> get payloads => {
    for (final entry in sessions.entries)
      entry.key: jsonEncode(entry.value.toJson()),
  };

  @override
  Future<void> save(LearningSession session) async {
    if (writeGate != null) await writeGate!.future;
    if (failWrites) throw StateError('disk unavailable');
    sessions[session.id] = _copy(session);
  }

  bool strictUpdates = false;

  @override
  Future<bool> update(LearningSession session) async {
    if (writeGate != null) await writeGate!.future;
    if (failWrites) throw StateError('disk unavailable');
    if (strictUpdates && !sessions.containsKey(session.id)) return false;
    sessions[session.id] = _copy(session);
    return true;
  }

  @override
  Future<LearningSession?> load(String id) async => sessions[id];
  @override
  Future<List<LearningSession>> all() async => sessions.values.toList();
  @override
  Future<void> delete(String id) async {
    if (failWrites) throw StateError('disk unavailable');
    sessions.remove(id);
  }

  @override
  Future<void> deleteAll() async {
    if (failWrites) throw StateError('disk unavailable');
    sessions.clear();
  }

  @override
  Future<String> export() async => encodeBackup(
    sessions.values.toList(),
    DateTime.now().toUtc(),
    topics: decodeImportedTopics(settings[importedTopicsSetting]),
  );

  @override
  Future<RestoreReport> planRestore(List<LearningSession> incoming) async =>
      classifyRestore(incoming, payloads);

  @override
  Future<RestoreReport> restore(List<LearningSession> incoming) async {
    restoreCalls++;
    final report = classifyRestore(incoming, payloads);
    if (failWrites || failRestore) throw StateError('disk unavailable');
    for (final session in report.added) {
      sessions[session.id] = _copy(session);
    }
    return report;
  }

  @override
  Future<String?> setting(String key) async => settings[key];
  @override
  Future<void> saveSetting(String key, String value) async {
    final gate = settingGate;
    if (gate != null) await gate.future;
    settings[key] = value;
  }
}
