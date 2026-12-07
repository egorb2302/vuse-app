import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../domain/learning_session.dart';
import 'backup.dart';
import 'session_store.dart';
import 'topic_import.dart';

const autoBackupFileName = 'vuse-backup.json';
const autoBackupSetting = 'autoBackup';
const autoBackupFailuresBeforeNotice = 3;

enum AutoBackupProblem {
  lost,
  failed,
  tooLarge,
  unavailable,
  occupied,
  unrestored,
  diverged,
  unreadable,
}

class BackupTargetException implements Exception {
  const BackupTargetException(this.problem);
  final AutoBackupProblem problem;

  @override
  String toString() => 'BackupTargetException(${problem.name})';
}

class BackupLocation {
  const BackupLocation({
    required this.uri,
    required this.name,
    this.place = '',
    this.size,
  });
  final String uri;
  final String name;
  final String place;
  final int? size;
}

abstract interface class BackupTarget {
  Future<BackupLocation?> create(String name);
  Future<Uint8List> read(String uri);
  Future<void> write(String uri, Uint8List bytes);
  Future<void> release(String uri);
}

class DeviceBackupTarget implements BackupTarget {
  const DeviceBackupTarget();

  static const _channel = MethodChannel('dev.vuse.vuse/backup');

  @override
  Future<BackupLocation?> create(String name) async {
    final Map<String, Object?>? picked;
    try {
      picked = await _channel.invokeMapMethod<String, Object?>('create', {
        'name': name,
      });
    } on PlatformException {
      throw const BackupTargetException(AutoBackupProblem.unavailable);
    } on MissingPluginException {
      throw const BackupTargetException(AutoBackupProblem.unavailable);
    }
    final uri = picked?['uri'];
    if (picked == null || uri is! String || uri.isEmpty) return null;
    final size = picked['size'];
    return BackupLocation(
      uri: uri,
      name: picked['name'] as String? ?? name,
      place: picked['place'] as String? ?? '',
      size: size is int ? size : null,
    );
  }

  @override
  Future<Uint8List> read(String uri) async {
    try {
      return await _channel.invokeMethod<Uint8List>('read', {
            'uri': uri,
            'maxBytes': backupMaxBytes,
          }) ??
          Uint8List(0);
    } on PlatformException catch (error) {
      throw BackupTargetException(
        error.code == 'too_large'
            ? AutoBackupProblem.occupied
            : AutoBackupProblem.unreadable,
      );
    } on MissingPluginException {
      throw const BackupTargetException(AutoBackupProblem.unreadable);
    }
  }

  @override
  Future<void> write(String uri, Uint8List bytes) async {
    try {
      await _channel.invokeMethod<void>('write', {'uri': uri, 'bytes': bytes});
    } on PlatformException catch (error) {
      throw BackupTargetException(
        error.code == 'lost'
            ? AutoBackupProblem.lost
            : AutoBackupProblem.failed,
      );
    } on MissingPluginException {
      throw const BackupTargetException(AutoBackupProblem.failed);
    }
  }

  @override
  Future<void> release(String uri) async {
    try {
      await _channel.invokeMethod<void>('release', {'uri': uri});
    } catch (_) {}
  }
}

bool fitsOneBackup(List<LearningSession> sessions) =>
    sessions.length <= backupMaxSessions &&
    sessions.every(
      (session) =>
          session.attempts.length <= backupMaxAttempts &&
          utf8.encode(jsonEncode(session.toJson())).length <=
              backupMaxSessionBytes,
    );

Future<Backup> _decodeInBackground(Uint8List bytes) =>
    compute(decodeBackup, bytes);

class AutoBackup extends ChangeNotifier {
  AutoBackup({
    required this.store,
    this.target = const DeviceBackupTarget(),
    this.idle = const Duration(seconds: 15),
    this.soon = const Duration(seconds: 1),
    this.writeTimeout = const Duration(seconds: 60),
    this.readTimeout = const Duration(seconds: 30),
    Future<Backup> Function(Uint8List bytes)? decode,
    DateTime Function()? now,
  }) : _decode = decode ?? _decodeInBackground,
       _now = now ?? DateTime.now;

  final SessionRepository store;
  final BackupTarget target;
  final Duration idle;
  final Duration soon;
  final Duration writeTimeout;
  final Duration readTimeout;
  final Future<Backup> Function(Uint8List bytes) _decode;
  final DateTime Function() _now;

  BackupLocation? _location;
  DateTime? _savedAt;
  AutoBackupProblem? _problem;
  int _failures = 0;
  bool _pending = false;
  bool _writing = false;
  bool _dirty = false;
  bool _background = false;
  bool _disposed = false;
  Timer? _timer;
  Future<void> _queue = Future.value();

  BackupLocation? get location => _location;
  DateTime? get savedAt => _savedAt;
  AutoBackupProblem? get problem => _problem;
  bool get writing => _writing;
  bool get enabled => _location != null;
  bool get stopped =>
      _location != null &&
      (_problem == AutoBackupProblem.lost ||
          _problem == AutoBackupProblem.tooLarge);
  bool get needsAttention =>
      stopped ||
      (_location != null &&
          _problem == AutoBackupProblem.failed &&
          _failures >= autoBackupFailuresBeforeNotice);

  String _state() {
    final location = _location;
    if (location == null) return '';
    return jsonEncode({
      'uri': location.uri,
      'name': location.name,
      'place': location.place,
      'savedAt': _savedAt?.toIso8601String(),
      'problem': _problem?.name,
      'failures': _failures,
      'pending': _pending,
    });
  }

  Future<void> _persist() async {
    try {
      await store.saveSetting(autoBackupSetting, _state());
    } catch (_) {}
  }

  Future<void> load() async {
    try {
      final raw = await store.setting(autoBackupSetting);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return;
      final uri = data['uri'];
      if (uri is! String || uri.isEmpty) return;
      final name = data['name'];
      final place = data['place'];
      final saved = data['savedAt'];
      final failures = data['failures'];
      _location = BackupLocation(
        uri: uri,
        name: name is String ? name : '',
        place: place is String ? place : '',
      );
      _savedAt = saved is String ? DateTime.tryParse(saved) : null;
      _problem = AutoBackupProblem.values.asNameMap()[data['problem']];
      _failures = failures is int && failures > 0 ? failures : 0;
      _pending = data['pending'] == true;
      if (!stopped) {
        final last = _savedAt;
        if (_pending ||
            _problem != null ||
            last == null ||
            (await store.all()).any((s) => s.updatedAt.isAfter(last))) {
          changed();
        }
      }
    } catch (_) {
    } finally {
      _notify();
    }
  }

  void changed() {
    if (_location == null || _disposed || stopped) return;
    _dirty = true;
    if (!_pending) {
      _pending = true;
      unawaited(_persist());
    }
    _timer?.cancel();
    _timer = Timer(_background ? soon : idle, () => unawaited(flush()));
  }

  void lifecycle(AppLifecycleState state) {
    _background = state != AppLifecycleState.resumed;
    if (_background) unawaited(flush());
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (!_dirty) return _queue;
    return _enqueue(force: false);
  }

  Future<void> backUpNow() {
    _timer?.cancel();
    _timer = null;
    return _enqueue(force: true);
  }

  Future<AutoBackupProblem?> choose() async {
    final BackupLocation? picked;
    try {
      picked = await target.create(autoBackupFileName);
    } on BackupTargetException catch (error) {
      return error.problem;
    }
    if (picked == null || _disposed) return null;
    final previous = _location;
    final AutoBackupProblem? refusal;
    try {
      refusal = await _refusal(picked);
    } catch (_) {
      if (picked.uri != previous?.uri) await target.release(picked.uri);
      rethrow;
    }
    if (refusal != null) {
      if (picked.uri != previous?.uri) await target.release(picked.uri);
      return refusal;
    }
    final next = BackupLocation(
      uri: picked.uri,
      name: picked.name,
      place: picked.place,
    );
    final saved = (
      location: _location,
      savedAt: _savedAt,
      problem: _problem,
      failures: _failures,
      pending: _pending,
    );
    _location = next;
    _savedAt = null;
    _problem = null;
    _failures = 0;
    _pending = true;
    try {
      await store.saveSetting(autoBackupSetting, _state());
    } catch (_) {
      _location = saved.location;
      _savedAt = saved.savedAt;
      _problem = saved.problem;
      _failures = saved.failures;
      _pending = saved.pending;
      if (picked.uri != previous?.uri) await target.release(picked.uri);
      rethrow;
    }
    if (previous != null && previous.uri != picked.uri) {
      unawaited(target.release(previous.uri));
    }
    _notify();
    await backUpNow();
    return null;
  }

  Future<AutoBackupProblem?> _refusal(BackupLocation picked) async {
    final Uint8List bytes;
    try {
      bytes = await target.read(picked.uri).timeout(readTimeout);
    } on BackupTargetException catch (error) {
      if (error.problem == AutoBackupProblem.occupied) return error.problem;
      return picked.size == 0 ? null : AutoBackupProblem.unreadable;
    } catch (_) {
      return picked.size == 0 ? null : AutoBackupProblem.unreadable;
    }
    if (bytes.isEmpty) {
      return (picked.size ?? 0) > 0 ? AutoBackupProblem.unreadable : null;
    }
    final Backup existing;
    try {
      existing = await _decode(bytes);
    } catch (_) {
      return AutoBackupProblem.occupied;
    }
    final report = await store.planRestore(existing.sessions);
    if (report.added.isNotEmpty) return AutoBackupProblem.unrestored;
    if (newImportedTopics(await loadImportedTopics(store), existing.topics) >
        0) {
      return AutoBackupProblem.unrestored;
    }
    for (final incoming in report.conflicts) {
      final local = await store.load(incoming.id);
      if (local == null || incoming.updatedAt.isAfter(local.updatedAt)) {
        return AutoBackupProblem.diverged;
      }
    }
    return null;
  }

  Future<void> turnOff() async {
    final location = _location;
    if (location == null) return;
    final saved = (
      savedAt: _savedAt,
      problem: _problem,
      failures: _failures,
      pending: _pending,
      dirty: _dirty,
    );
    _timer?.cancel();
    _timer = null;
    _dirty = false;
    _location = null;
    _savedAt = null;
    _problem = null;
    _failures = 0;
    _pending = false;
    _notify();
    try {
      await store.saveSetting(autoBackupSetting, '');
    } catch (_) {
      _location = location;
      _savedAt = saved.savedAt;
      _problem = saved.problem;
      _failures = saved.failures;
      _pending = saved.pending;
      _dirty = saved.dirty;
      _notify();
      rethrow;
    }
    await target.release(location.uri);
  }

  Future<void> _enqueue({required bool force}) {
    final next = _queue.then((_) => _write(force: force));
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> _write({required bool force}) async {
    final location = _location;
    if (location == null || _disposed) return;
    if (!force && (!_dirty || stopped)) return;
    bool current() => !_disposed && _location?.uri == location.uri;
    _dirty = false;
    _writing = true;
    _notify();
    final started = _now().toUtc();
    AutoBackupProblem? problem;
    try {
      final sessions = await store.all();
      if (!fitsOneBackup(sessions)) {
        throw const BackupTargetException(AutoBackupProblem.tooLarge);
      }
      final bytes = utf8.encode(
        encodeBackup(
          sessions,
          started,
          topics: await loadImportedTopics(store),
        ),
      );
      if (bytes.length > backupMaxBytes) {
        throw const BackupTargetException(AutoBackupProblem.tooLarge);
      }
      await target.write(location.uri, bytes).timeout(writeTimeout);
    } on BackupTargetException catch (error) {
      problem = error.problem;
    } catch (_) {
      problem = AutoBackupProblem.failed;
    }
    _writing = false;
    if (!current()) {
      _notify();
      return;
    }
    _problem = problem;
    if (problem == null) {
      _savedAt = started;
      _failures = 0;
      if (!_dirty) _pending = false;
    } else if (problem == AutoBackupProblem.failed) {
      _failures++;
      _dirty = true;
    }
    _notify();
    await _persist();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class BackedUpRepository implements SessionRepository {
  BackedUpRepository(this.inner, this.backup);
  final SessionRepository inner;
  final AutoBackup backup;

  @override
  Future<void> save(LearningSession session) async {
    await inner.save(session);
    backup.changed();
  }

  @override
  Future<RestoreReport> restore(List<LearningSession> sessions) async {
    final report = await inner.restore(sessions);
    if (report.added.isNotEmpty) backup.changed();
    return report;
  }

  @override
  Future<bool> update(LearningSession session) async {
    final updated = await inner.update(session);
    if (updated) backup.changed();
    return updated;
  }

  void _removed() {
    if (backup.problem == AutoBackupProblem.tooLarge) {
      unawaited(backup.backUpNow().catchError((_) {}));
    } else {
      backup.changed();
    }
  }

  @override
  Future<void> delete(String id) async {
    await inner.delete(id);
    _removed();
  }

  @override
  Future<void> deleteAll() async {
    await inner.deleteAll();
    _removed();
  }

  @override
  Future<LearningSession?> load(String id) => inner.load(id);
  @override
  Future<List<LearningSession>> all() => inner.all();
  @override
  Future<String> export() => inner.export();
  @override
  Future<RestoreReport> planRestore(List<LearningSession> sessions) =>
      inner.planRestore(sessions);
  @override
  Future<String?> setting(String key) => inner.setting(key);
  @override
  Future<void> saveSetting(String key, String value) async {
    await inner.saveSetting(key, value);
    if (key == importedTopicsSetting) backup.changed();
  }
}
