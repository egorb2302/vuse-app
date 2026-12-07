import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/topics.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/l10n.dart';

import 'backup_fixtures.dart';

final exportedAt = DateTime.utc(2026, 11, 5, 8);

List<int> bytesOf(Object? value) => utf8.encode(jsonEncode(value));

Map<String, dynamic> envelope(List<Object?> sessions) => {
  'schemaVersion': backupSchemaVersion,
  'product': 'vuse',
  'exportedAt': '2026-11-05T08:00:00.000Z',
  'sessions': sessions,
};

Map<String, dynamic> jsonOf(LearningSession session) =>
    jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>;

Matcher rejectedWith(BackupProblem problem) => throwsA(
  isA<BackupException>().having((error) => error.problem, 'problem', problem),
);

const v010Export = '''
{"schemaVersion":1,"product":"vuse","exportedAt":"2026-11-05T07:12:40.512Z","sessions":[
{"schemaVersion":1,"id":"1762326000123456","title":"Nil in Go","goal":"In this example, what happens before the error check, and what does a nil error tell you?","source":"In the example app.Run() executes first and returns an error value. If err is nil, no error was returned.","sourceLabel":"vuse learning passage","sourceUrl":"https://go.dev/ref/spec","transferQuestion":"What changes if err is not nil?","createdAt":"2026-11-05T07:00:00.000Z","updatedAt":"2026-11-05T07:05:00.250Z","stage":"followUp","draft":"Partial answer","usedHelp":false,"attempts":[{"kind":"explanation","text":"app.Run() runs first. A nil err means no error.","at":"2026-11-05T07:02:00.000Z","usedHelp":true,"prompt":"In this example, what happens before the error check, and what does a nil error tell you?","feedback":{"summary":"Your explanation matches the passage.","findings":[{"kind":"correct","answerQuote":"app.Run() runs first.","explanation":"The passage says it executes first.","evidenceQuote":"app.Run() executes first"}],"followUp":{"question":"What does a non-nil err mean?","purpose":"Extend the idea to failure."}}}],"reviewAt":null,"feedback":{"summary":"Your explanation matches the passage.","findings":[{"kind":"correct","answerQuote":"app.Run() runs first.","explanation":"The passage says it executes first.","evidenceQuote":"app.Run() executes first"}],"followUp":{"question":"What does a non-nil err mean?","purpose":"Extend the idea to failure."}}}
]}
''';

void main() {
  test('every representative state survives an export and restore exactly', () {
    final sessions = representativeSessions();
    final backup = decodeBackup(
      utf8.encode(encodeBackup(sessions, exportedAt)),
    );
    expect(backup.exportedAt, exportedAt);
    expect(
      backup.sessions.map((session) => canonicalJson(session.toJson())),
      sessions.map((session) => canonicalJson(session.toJson())),
    );
    final byId = {for (final session in backup.sessions) session.id: session};
    final explaining = byId[fixtureExplaining().id]!;
    expect(explaining.stage, SessionStage.explaining);
    expect(explaining.draft, 'A nil error means nothing failed');
    expect(explaining.usedHelp, isTrue);
    final pending = byId[fixturePending().id]!;
    expect(pending.stage, SessionStage.awaitingFeedback);
    expect(pending.attempts.single.feedback, isNull);
    expect(pending.feedback, isNull);
    final followUp = byId[fixturePendingFollowUp().id]!;
    expect(followUp.stage, SessionStage.awaitingFeedback);
    expect(followUp.attempts.last.feedback, isNull);
    expect(followUp.attempts.last.usedHelp, isTrue);
    expect(
      followUp.attempts.last.prompt,
      'What does a non-nil error tell you?',
    );
    expect(followUp.feedback, followUp.attempts.first.feedback);
    final review = byId[fixtureReview().id]!;
    expect(review.stage, SessionStage.reviewDue);
    expect(review.reviewAt, fixtureReview().reviewAt);
    expect(review.attempts.map((attempt) => attempt.kind), [
      AttemptKind.explanation,
      AttemptKind.followUp,
      AttemptKind.revision,
      AttemptKind.transfer,
    ]);
    expect(review.createdAt.microsecond, 456);
    expect(review.attempts.first.at.isUtc, isTrue);
  });

  test('a v0.1.0 export and its defaulted legacy fields are accepted', () {
    final backup = decodeBackup(utf8.encode(v010Export));
    final session = backup.sessions.single;
    expect(session.id, '1762326000123456');
    expect(session.stage, SessionStage.followUp);
    expect(session.currentQuestion, 'What does a non-nil err mean?');
    expect(session.updatedAt, DateTime.utc(2026, 11, 5, 7, 5, 0, 250));

    final legacy = jsonOf(fixtureChecked())
      ..remove('sourceLabel')
      ..['sourceUrl'] = null;
    (legacy['attempts'] as List).cast<Map>().single.remove('prompt');
    final restored = decodeBackup([
      ...utf8.encode('﻿'),
      ...bytesOf(envelope([legacy])),
    ]).sessions.single;
    expect(restored.sourceLabel, 'Your material');
    expect(restored.sourceUrl, '');
    expect(restored.attempts.single.prompt, '');
  });

  test('sessions from every prepared topic fit the restore limits', () {
    final now = DateTime.utc(2026, 11, 5);
    final sessions = [
      for (final (index, topic) in preparedTopics.indexed)
        LearningSession(
          id: '${1762300000000000 + index}',
          title: topic.title,
          goal: topic.question,
          source: topic.source,
          sourceLabel: topic.sourceLabel,
          sourceUrl: topic.sourceUrl,
          transferQuestion: topic.transferQuestion,
          createdAt: now,
          updatedAt: now,
        ).saveDraft('x' * 6000, now),
    ];
    expect(
      decodeBackup(utf8.encode(encodeBackup(sessions, now))).sessions,
      hasLength(preparedTopics.length),
    );
  });

  test('files that are not intact vuse backups are rejected', () {
    final valid = encodeBackup(representativeSessions(), exportedAt);
    final cases = <List<int>, BackupProblem>{
      [0xff, 0xfe, 0x00]: BackupProblem.damaged,
      <int>[]: BackupProblem.damaged,
      utf8.encode(valid.substring(0, valid.length - 40)): BackupProblem.damaged,
      utf8.encode('[]'): BackupProblem.notBackup,
      bytesOf({...envelope([]), 'product': 'other'}): BackupProblem.notBackup,
      bytesOf({...envelope([]), 'schemaVersion': backupSchemaVersion + 1}):
          BackupProblem.newerVersion,
      bytesOf({...envelope([]), 'schemaVersion': '1'}): BackupProblem.notBackup,
      bytesOf({...envelope([]), 'schemaVersion': 0}): BackupProblem.notBackup,
      utf8.encode(
        jsonEncode(envelope([])).replaceFirst(
          '"schemaVersion":$backupSchemaVersion',
          '"schemaVersion":$backupSchemaVersion.0',
        ),
      ): BackupProblem.notBackup,
      bytesOf({...envelope([]), 'sessions': {}}): BackupProblem.notBackup,
      bytesOf({...envelope([]), 'exportedAt': 'yesterday'}):
          BackupProblem.invalidSession,
      List.filled(backupMaxBytes + 1, 32): BackupProblem.tooLarge,
      bytesOf(envelope(List.filled(backupMaxSessions + 1, {}))):
          BackupProblem.tooManySessions,
      bytesOf(envelope([jsonOf(fixtureChecked()), jsonOf(fixtureChecked())])):
          BackupProblem.duplicateSession,
    };
    for (final entry in cases.entries) {
      expect(() => decodeBackup(entry.key), rejectedWith(entry.value));
    }
    expect(decodeBackup(bytesOf(envelope([]))).sessions, isEmpty);
  });

  test(
    'invalid fields, quotations and session states reject the whole file',
    () {
      Map<String, dynamic> feedbackOf(
        Map<String, dynamic> json, [
        int attempt = 0,
      ]) =>
          ((json['attempts'] as List)[attempt]
                  as Map<String, dynamic>)['feedback']
              as Map<String, dynamic>;
      Map<String, dynamic> firstFinding(Map<String, dynamic> json) =>
          (feedbackOf(json)['findings'] as List).first as Map<String, dynamic>;
      final checked = fixtureChecked;
      final mutations =
          <
            String,
            (LearningSession Function(), void Function(Map<String, dynamic>))
          >{
            'id with a path': (checked, (json) => json['id'] = '../one'),
            'empty id': (checked, (json) => json['id'] = ''),
            'long id': (checked, (json) => json['id'] = 'a' * 65),
            'numeric id': (checked, (json) => json['id'] = 17),
            'session version': (
              checked,
              (json) => json['schemaVersion'] = sessionSchemaVersion + 1,
            ),
            'unknown stage': (checked, (json) => json['stage'] = 'done'),
            'unknown attempt kind': (
              checked,
              (json) => (json['attempts'] as List).first['kind'] = 'essay',
            ),
            'string flag': (checked, (json) => json['usedHelp'] = 'true'),
            'date without time': (
              checked,
              (json) => json['createdAt'] = '2026-11-01',
            ),
            'impossible month': (
              checked,
              (json) => json['createdAt'] = '2026-13-01T00:00:00.000Z',
            ),
            'offset time': (
              checked,
              (json) => json['updatedAt'] = '2026-11-01T10:00:00.000+04:00',
            ),
            'numeric time': (checked, (json) => json['updatedAt'] = 1762000000),
            'implausible year': (
              checked,
              (json) => (json['attempts'] as List).first['at'] =
                  '1969-12-31T23:59:59.000Z',
            ),
            'invalid review time': (
              fixtureReview,
              (json) => json['reviewAt'] = 'soon',
            ),
            'blank title': (checked, (json) => json['title'] = '  '),
            'long title': (checked, (json) => json['title'] = 't' * 201),
            'long source': (
              checked,
              (json) => json['source'] =
                  fixtureSource + 's' * (12001 - fixtureSource.length),
            ),
            'long draft': (
              fixtureExplaining,
              (json) => json['draft'] = 'd' * 6001,
            ),
            'missing draft': (
              fixtureExplaining,
              (json) => json.remove('draft'),
            ),
            'answer quote not in answer': (
              checked,
              (json) {
                firstFinding(json)['answerQuote'] = 'invented claim';
                json['feedback'] = feedbackOf(json);
              },
            ),
            'evidence not in source': (
              checked,
              (json) {
                firstFinding(json)['evidenceQuote'] = 'invented evidence';
                json['feedback'] = feedbackOf(json);
              },
            ),
            'unverified with evidence': (
              checked,
              (json) {
                ((feedbackOf(json)['findings'] as List)[1]
                        as Map)['evidenceQuote'] =
                    'A nil error';
                json['feedback'] = feedbackOf(json);
              },
            ),
            'extra feedback field': (
              checked,
              (json) {
                feedbackOf(json)['model'] = 'any';
                json['feedback'] = feedbackOf(json);
              },
            ),
            'no findings': (
              checked,
              (json) {
                feedbackOf(json)['findings'] = [];
                json['feedback'] = feedbackOf(json);
              },
            ),
            'six findings': (
              checked,
              (json) {
                feedbackOf(json)['findings'] = List.filled(
                  6,
                  firstFinding(json),
                );
                json['feedback'] = feedbackOf(json);
              },
            ),
            'missing purpose': (
              checked,
              (json) {
                (feedbackOf(json)['followUp'] as Map).remove('purpose');
                json['feedback'] = feedbackOf(json);
              },
            ),
            'long summary': (
              checked,
              (json) {
                feedbackOf(json)['summary'] = 's' * 501;
                json['feedback'] = feedbackOf(json);
              },
            ),
            'top feedback differs from its attempt': (
              checked,
              (json) => json['feedback'] = {
                ...feedbackOf(json),
                'summary': 'Different summary.',
              },
            ),
            'top feedback missing': (
              checked,
              (json) => json['feedback'] = null,
            ),
            'pending stage with checked attempt': (
              checked,
              (json) => json['stage'] = 'awaitingFeedback',
            ),
            'feedback stage with pending attempt': (
              fixturePending,
              (json) => json['stage'] = 'feedback',
            ),
            'pending stage without attempts': (
              fixtureExplaining,
              (json) => json['stage'] = 'awaitingFeedback',
            ),
            'v1 explaining stage with attempts': (
              checked,
              (json) => json
                ..['schemaVersion'] = 1
                ..['stage'] = 'explaining',
            ),
            'v1 unchecked earlier attempt': (
              fixtureReview,
              (json) {
                json['schemaVersion'] = 1;
                (json['attempts'] as List)[1]['feedback'] = null;
              },
            ),
            'first attempt is not an explanation': (
              fixturePending,
              (json) => (json['attempts'] as List).first['kind'] = 'followUp',
            ),
            'v1 second explanation': (
              fixtureReview,
              (json) {
                json['schemaVersion'] = 1;
                (json['attempts'] as List)[2]['kind'] = 'explanation';
              },
            ),
            'feedback without attempts': (
              fixtureExplaining,
              (json) => json['feedback'] = feedbackOf(jsonOf(fixtureChecked())),
            ),
          };
      final neighbour = jsonOf(fixtureBase('valid-neighbour'));
      for (final entry in mutations.entries) {
        final json = jsonOf(entry.value.$1());
        entry.value.$2(json);
        expect(
          () => decodeBackup(bytesOf(envelope([neighbour, json]))),
          rejectedWith(BackupProblem.invalidSession),
          reason: entry.key,
        );
      }
      final lone = jsonEncode(
        envelope([jsonOf(checked())..['title'] = 'LONE-SURROGATE']),
      ).replaceFirst('LONE-SURROGATE', r'Go \ud800 errors');
      expect(
        () => decodeBackup(utf8.encode(lone)),
        rejectedWith(BackupProblem.invalidSession),
      );
      expect(
        decodeBackup(bytesOf(envelope([neighbour]))).sessions,
        hasLength(1),
      );
    },
  );

  test('attempt count and stored session size limits are enforced', () {
    Map<String, dynamic> session(int attempts, {bool large = false}) {
      final source = 'S' * 12000;
      String answer(int index) => large ? 'A' * 6000 : 'Answer $index';
      Map<String, dynamic> feedback(String text) => {
        'summary': large ? 'y' * 500 : 'Fixture summary.',
        'findings': [
          {
            'kind': 'correct',
            'answerQuote': large ? text.substring(0, 800) : text,
            'explanation': large ? 'x' * 1000 : 'Fixture explanation.',
            'evidenceQuote': source.substring(0, large ? 1500 : 40),
          },
        ],
        'followUp': {
          'question': large ? 'q' * 600 : 'What next?',
          'purpose': large ? 'p' * 400 : 'Fixture purpose.',
        },
      };
      final items = [
        for (var i = 0; i < attempts; i++)
          {
            'kind': i == 0 ? 'explanation' : 'delayedReview',
            'text': answer(i),
            'at': '2026-11-01T10:00:00.000Z',
            'usedHelp': false,
            'prompt': large ? 'P' * 800 : 'Prompt',
            'feedback': feedback(answer(i)),
          },
      ];
      return {
        ...jsonOf(fixtureBase('long-session')),
        'source': source,
        'stage': 'reviewDue',
        'attempts': items,
        'reviewAt': '2026-11-03T10:00:00.000Z',
        'feedback': items.last['feedback'],
      };
    }

    expect(
      decodeBackup(bytesOf(envelope([session(backupMaxAttempts)])))
          .sessions
          .single
          .attempts,
      hasLength(backupMaxAttempts),
    );
    expect(
      () => decodeBackup(bytesOf(envelope([session(backupMaxAttempts + 1)]))),
      rejectedWith(BackupProblem.invalidSession),
    );
    final fits = decodeBackup(bytesOf(envelope([session(80, large: true)])))
        .sessions
        .single;
    expect(
      utf8.encode(jsonEncode(fits.toJson())).length,
      lessThan(backupMaxSessionBytes),
    );
    final tooLarge = bytesOf(envelope([session(95, large: true)]));
    expect(tooLarge.length, lessThan(backupMaxBytes));
    expect(
      () => decodeBackup(tooLarge),
      rejectedWith(BackupProblem.invalidSession),
    );
    final early = jsonOf(fixtureChecked());
    (early['attempts'] as List).first['at'] = '1970-01-01T00:00:00.000Z';
    expect(decodeBackup(bytesOf(envelope([early]))).sessions, hasLength(1));
  });

  test('settings and unknown content in a file are ignored, not restored', () {
    final session = jsonOf(fixtureChecked())
      ..['gatewayToken'] = 'test-only-secret-in-session'
      ..['apiBase'] = 'https://attacker.invalid';
    ((session['attempts'] as List).first as Map)['debug'] =
        'test-only-secret-in-attempt';
    final backup = decodeBackup(
      bytesOf({
        ...envelope([session]),
        'settings': {
          'gatewayToken': 'test-only-secret-in-settings',
          'apiBase': 'https://attacker.invalid',
        },
      }),
    );
    final restored = canonicalJson(backup.sessions.single.toJson());
    expect(restored, isNot(contains('test-only-secret')));
    expect(restored, isNot(contains('attacker')));
    expect(restored, canonicalJson(fixtureChecked().toJson()));
  });

  test('messages never echo file content', () {
    final en = lookupAppLocalizations(const Locale('en'));
    for (final problem in BackupProblem.values) {
      final message = backupMessage(en, problem);
      expect(message, endsWith('Nothing was changed.'));
      expect(message, isNot(contains('{')));
    }
    for (final code in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(code);
      expect(
        backupMessage(l10n, BackupProblem.tooManySessions),
        contains('$backupMaxSessions'),
        reason: code.languageCode,
      );
    }
  });

  test(
    'restore classification adds new, skips identical and keeps conflicts',
    () {
      final checked = fixtureChecked();
      final pending = fixturePending();
      final review = fixtureReview();
      final draft = fixtureExplaining();
      final reordered = jsonEncode(
        Map.fromEntries(checked.toJson().entries.toList().reversed),
      );
      final changed = jsonEncode(
        fixtureExplaining()
            .saveDraft('A different local draft', fixtureAt(30))
            .toJson(),
      );
      final report = classifyRestore(
        [checked, pending, review, draft],
        {checked.id: reordered, review.id: '{"broken"', draft.id: changed},
      );
      expect(report.added.map((session) => session.id), [pending.id]);
      expect(report.identical.map((session) => session.id), [checked.id]);
      expect(report.conflicts.map((session) => session.id), [
        review.id,
        draft.id,
      ]);
    },
  );
}
