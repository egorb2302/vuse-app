import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:vuse/data/auto_backup.dart';
import 'package:vuse/data/backup.dart';

import 'memory_store.dart';

class FakeTarget implements BackupTarget {
  final writes = <(String, Uint8List)>[];
  final released = <String>[];
  int creates = 0;
  int reads = 0;
  BackupLocation? next = const BackupLocation(
    uri: 'content://docs/backup-1',
    name: 'vuse-backup.json',
    place: 'Drive',
    size: 0,
  );
  Uint8List existing = Uint8List(0);
  AutoBackupProblem? createProblem;
  AutoBackupProblem? readProblem;
  AutoBackupProblem? writeProblem;
  Completer<void>? gate;

  @override
  Future<BackupLocation?> create(String name) async {
    creates++;
    if (createProblem != null) throw BackupTargetException(createProblem!);
    return next;
  }

  @override
  Future<Uint8List> read(String uri) async {
    reads++;
    if (readProblem != null) throw BackupTargetException(readProblem!);
    return existing;
  }

  @override
  Future<void> write(String uri, Uint8List bytes) async {
    if (gate != null) await gate!.future;
    if (writeProblem != null) throw BackupTargetException(writeProblem!);
    writes.add((uri, bytes));
  }

  @override
  Future<void> release(String uri) async => released.add(uri);
}

AutoBackup testBackup(
  MemoryStore store,
  FakeTarget target, {
  DateTime Function()? now,
  Duration writeTimeout = const Duration(seconds: 60),
}) => AutoBackup(
  store: store,
  target: target,
  now: now,
  writeTimeout: writeTimeout,
  decode: (bytes) async => decodeBackup(bytes),
);

Map<String, dynamic>? savedState(MemoryStore store) {
  final raw = store.settings[autoBackupSetting];
  if (raw == null || raw.isEmpty) return null;
  return jsonDecode(raw) as Map<String, dynamic>;
}
