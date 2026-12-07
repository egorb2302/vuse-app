import 'dart:convert';

import '../domain/learning_session.dart';
import 'assessment_client.dart';
import 'topic_import.dart';

const backupMaxBytes = 16 * 1024 * 1024;
const backupMaxSessions = 2000;
const backupMaxAttempts = 500;
const backupMaxSessionBytes = 1024 * 1024;

enum BackupProblem {
  unreadable,
  tooLarge,
  notBackup,
  newerVersion,
  damaged,
  tooManySessions,
  duplicateSession,
  invalidSession,
}

class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;

  @override
  String toString() => 'BackupException(${problem.name})';
}

class Backup {
  const Backup({
    required this.exportedAt,
    required this.sessions,
    this.topics = const [],
  });
  final DateTime exportedAt;
  final List<LearningSession> sessions;
  final List<ImportedTopic> topics;
}

const backupSchemaVersion = 2;

String encodeBackup(
  List<LearningSession> sessions,
  DateTime exportedAt, {
  List<ImportedTopic> topics = const [],
}) => jsonEncode({
  'schemaVersion': backupSchemaVersion,
  'product': 'vuse',
  'exportedAt': exportedAt.toUtc().toIso8601String(),
  'sessions': sessions.map((session) => session.toJson()).toList(),
  if (topics.isNotEmpty)
    'importedTopics': topics.map((topic) => topic.toJson()).toList(),
});

Backup decodeBackup(List<int> bytes) {
  if (bytes.length > backupMaxBytes) {
    throw const BackupException(BackupProblem.tooLarge);
  }
  final Object? root;
  try {
    var text = utf8.decode(bytes);
    if (text.startsWith('﻿')) text = text.substring(1);
    root = jsonDecode(text);
  } on FormatException {
    throw const BackupException(BackupProblem.damaged);
  }
  if (root is! Map<String, dynamic> || root['product'] != 'vuse') {
    throw const BackupException(BackupProblem.notBackup);
  }
  final version = root['schemaVersion'];
  if (version is int && version > backupSchemaVersion) {
    throw const BackupException(BackupProblem.newerVersion);
  }
  if (version is! int || version < 1 || root['sessions'] is! List) {
    throw const BackupException(BackupProblem.notBackup);
  }
  final items = root['sessions'] as List;
  if (items.length > backupMaxSessions) {
    throw const BackupException(BackupProblem.tooManySessions);
  }
  try {
    final exportedAt = _time(root['exportedAt']);
    final ids = <String>{};
    final sessions = <LearningSession>[];
    for (final item in items) {
      final session = _session(item, version);
      if (!ids.add(session.id)) {
        throw const BackupException(BackupProblem.duplicateSession);
      }
      sessions.add(session);
    }
    return Backup(
      exportedAt: exportedAt,
      sessions: List.unmodifiable(sessions),
      topics: List.unmodifiable(importedTopicsFromJson(root['importedTopics'])),
    );
  } on _Invalid {
    throw const BackupException(BackupProblem.invalidSession);
  }
}

String canonicalJson(Object? value) => jsonEncode(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key as String).toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return [for (final item in value) _sorted(item)];
  return value;
}

enum RestoreDecision { add, identical, conflict }

RestoreDecision decideRestore(LearningSession incoming, String? localPayload) {
  if (localPayload == null) return RestoreDecision.add;
  try {
    final local = LearningSession.fromJson(
      jsonDecode(localPayload) as Map<String, dynamic>,
    );
    return canonicalJson(local.toJson()) == canonicalJson(incoming.toJson())
        ? RestoreDecision.identical
        : RestoreDecision.conflict;
  } catch (_) {
    return RestoreDecision.conflict;
  }
}

class RestoreReport {
  const RestoreReport({
    required this.added,
    required this.identical,
    required this.conflicts,
    this.topicsAdded = 0,
  });
  final List<LearningSession> added;
  final List<LearningSession> identical;
  final List<LearningSession> conflicts;
  final int topicsAdded;
}

RestoreReport classifyRestore(
  List<LearningSession> sessions,
  Map<String, String> localPayloads,
) {
  final added = <LearningSession>[];
  final identical = <LearningSession>[];
  final conflicts = <LearningSession>[];
  for (final session in sessions) {
    switch (decideRestore(session, localPayloads[session.id])) {
      case RestoreDecision.add:
        added.add(session);
      case RestoreDecision.identical:
        identical.add(session);
      case RestoreDecision.conflict:
        conflicts.add(session);
    }
  }
  return RestoreReport(
    added: List.unmodifiable(added),
    identical: List.unmodifiable(identical),
    conflicts: List.unmodifiable(conflicts),
  );
}

class _Invalid implements Exception {
  const _Invalid();
}

Never _fail() => throw const _Invalid();

final _sessionId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _utcTime = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?Z$',
);

bool _unpairedSurrogate(String value) {
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (i + 1 >= value.length) return true;
      final next = value.codeUnitAt(i + 1);
      if (next < 0xdc00 || next > 0xdfff) return true;
      i++;
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return true;
    }
  }
  return false;
}

String _text(Object? value, int max, {bool required = true}) {
  if (value is! String ||
      value.length > max ||
      (required && value.trim().isEmpty) ||
      _unpairedSurrogate(value)) {
    _fail();
  }
  return value;
}

String _legacyText(
  Map<String, dynamic> json,
  String key,
  String fallback,
  int max,
) => json[key] == null ? fallback : _text(json[key], max, required: false);

bool _flag(Object? value) => value is bool ? value : _fail();

T _named<T extends Enum>(List<T> values, Object? value) {
  for (final item in values) {
    if (item.name == value) return item;
  }
  _fail();
}

DateTime _time(Object? value) {
  if (value is! String) _fail();
  final match = _utcTime.firstMatch(value);
  if (match == null) _fail();
  final parts = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
  final DateTime parsed;
  try {
    parsed = DateTime.parse(value).toUtc();
  } on FormatException {
    _fail();
  }
  if (parts[0] < 1970 ||
      parsed.year != parts[0] ||
      parsed.month != parts[1] ||
      parsed.day != parts[2] ||
      parsed.hour != parts[3] ||
      parsed.minute != parts[4] ||
      parsed.second != parts[5]) {
    _fail();
  }
  return parsed;
}

Map<String, dynamic> _object(Object? value, Set<String> keys) {
  if (value is! Map<String, dynamic> ||
      value.length != keys.length ||
      !value.keys.every(keys.contains)) {
    _fail();
  }
  return value;
}

Map<String, dynamic> _feedback(Object? value, String source, String answer) {
  final json = _object(value, const {'summary', 'findings', 'followUp'});
  final findings = json['findings'];
  if (findings is! List) _fail();
  final follow = _object(json['followUp'], const {'question', 'purpose'});
  final checked = [
    for (final item in findings)
      _object(item, const {
        'kind',
        'answerQuote',
        'explanation',
        'evidenceQuote',
      }),
  ];
  final normalized = <String, dynamic>{
    'summary': _text(json['summary'], 500),
    'findings': [
      for (final item in checked)
        {
          'kind': _text(item['kind'], 20),
          'answerQuote': _text(item['answerQuote'], 800),
          'explanation': _text(item['explanation'], 1000),
          'evidenceQuote': _text(item['evidenceQuote'], 1500, required: false),
        },
    ],
    'followUp': {
      'question': _text(follow['question'], 600),
      'purpose': _text(follow['purpose'], 400),
    },
  };
  try {
    validateFeedback(normalized, source: source, answer: answer);
  } on AssessmentFailure {
    _fail();
  }
  return normalized;
}

SelfCheck _selfCheck(Object? value, String source) {
  final json = _object(value, const {'marks', 'note', 'at'});
  final marks = json['marks'];
  if (marks is! List || marks.length > selfCheckMaxMarks) _fail();
  return SelfCheck(
    marks: [for (final item in marks) _selfMark(item, source)],
    note: _text(json['note'], selfCheckMaxNote, required: false),
    at: _time(json['at']),
  );
}

SelfCheckMark _selfMark(Object? value, String source) {
  final json = _object(value, const {'quote', 'mark'});
  final quote = _text(json['quote'], selfCheckMaxQuote);
  if (!source.contains(quote)) _fail();
  return SelfCheckMark(
    quote: quote,
    mark: _named(SelfMark.values, json['mark']),
  );
}

List<FindingDispute> _disputes(Object? value, Map<String, dynamic>? feedback) {
  if (value == null) return const [];
  if (value is! List) _fail();
  if (value.isEmpty) return const [];
  final findings = feedback?['findings'];
  if (findings is! List) _fail();
  final seen = <int>{};
  return [
    for (final item in value)
      () {
        final json = _object(item, const {'finding', 'mark'});
        final index = json['finding'];
        if (index is! int ||
            index < 0 ||
            index >= findings.length ||
            !seen.add(index)) {
          _fail();
        }
        return FindingDispute(
          finding: index,
          mark: _named(DisputeMark.values, json['mark']),
        );
      }(),
  ];
}

LearningAttempt _attempt(Object? value, String source, bool current) {
  if (value is! Map<String, dynamic>) _fail();
  final text = _text(value['text'], 6000);
  final feedback = value['feedback'] == null
      ? null
      : _feedback(value['feedback'], source, text);
  return LearningAttempt(
    kind: _named(AttemptKind.values, value['kind']),
    text: text,
    at: _time(value['at']),
    usedHelp: _flag(value['usedHelp']),
    prompt: _legacyText(value, 'prompt', '', 800),
    feedback: feedback,
    selfCheck: !current || value['selfCheck'] == null
        ? null
        : _selfCheck(value['selfCheck'], source),
    disputes: current ? _disputes(value['disputes'], feedback) : const [],
  );
}

String? _audience(Object? value) {
  if (value == null) return null;
  if (value != beginnerAudience) _fail();
  return beginnerAudience;
}

String? _basedOn(Object? value, String own) {
  if (value == null) return null;
  if (value is! String || !_sessionId.hasMatch(value) || value == own) {
    _fail();
  }
  return value;
}

LearningSession _session(Object? value, int backupVersion) {
  if (value is! Map<String, dynamic>) _fail();
  final version = value['schemaVersion'];
  final id = value['id'];
  if (version is! int ||
      version < 1 ||
      version > backupVersion ||
      version > sessionSchemaVersion ||
      id is! String ||
      !_sessionId.hasMatch(id)) {
    _fail();
  }
  final current = version == sessionSchemaVersion;
  final source = _text(value['source'], 12000);
  final items = value['attempts'];
  if (items is! List || items.length > backupMaxAttempts) _fail();
  final attempts = [for (final item in items) _attempt(item, source, current)];
  final stage = _named(SessionStage.values, value['stage']);
  if (!current &&
      (stage == SessionStage.saved || stage == SessionStage.complete)) {
    _fail();
  }
  if (attempts.isEmpty
      ? stage != SessionStage.explaining
      : !current && stage == SessionStage.explaining) {
    _fail();
  }
  for (var i = 0; i < attempts.length; i++) {
    final last = i == attempts.length - 1;
    final pending = last && stage == SessionStage.awaitingFeedback;
    final unchecked = attempts[i].feedback == null;
    final explanation = attempts[i].kind == AttemptKind.explanation;
    if (pending && !unchecked) _fail();
    if (!current && unchecked != pending) _fail();
    if (i == 0 ? !explanation : !current && explanation) _fail();
  }
  final last = attempts.lastOrNull;
  if (stage == SessionStage.feedback && last?.feedback == null) _fail();
  if (stage == SessionStage.saved && last?.feedback != null) _fail();
  if (current && stage == SessionStage.followUp) {
    final question = (last?.feedback?['followUp'] as Map?)?['question'];
    if (question is! String || question.trim().isEmpty) _fail();
  }
  final latest = attempts
      .map((attempt) => attempt.feedback)
      .nonNulls
      .lastOrNull;
  final stored = value['feedback'];
  if (stored == null
      ? latest != null
      : latest == null || canonicalJson(stored) != canonicalJson(latest)) {
    _fail();
  }
  final session = LearningSession(
    id: id,
    title: _text(value['title'], 200),
    goal: _text(value['goal'], 800),
    source: source,
    sourceLabel: _legacyText(value, 'sourceLabel', 'Your material', 200),
    sourceUrl: _legacyText(value, 'sourceUrl', '', 2048),
    transferQuestion: _text(value['transferQuestion'], 800),
    createdAt: _time(value['createdAt']),
    updatedAt: _time(value['updatedAt']),
    stage: stage,
    draft: _text(value['draft'], 6000, required: false),
    usedHelp: _flag(value['usedHelp']),
    attempts: attempts,
    reviewAt: value['reviewAt'] == null ? null : _time(value['reviewAt']),
    feedback: latest,
    status: current
        ? _named(SessionStatus.values, value['status'])
        : SessionStatus.active,
    pinned: current ? _flag(value['pinned']) : false,
    audience: _audience(value['audience']),
    basedOn: _basedOn(value['basedOn'], id),
  );
  if (utf8.encode(jsonEncode(session.toJson())).length >
      backupMaxSessionBytes) {
    _fail();
  }
  return session;
}
