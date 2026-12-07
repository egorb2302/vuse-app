import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/domain/learning_session.dart';

import 'backup_fixtures.dart';

List<int> bytesOf(Object? value) => utf8.encode(jsonEncode(value));

Map<String, dynamic> envelope(List<Object?> sessions, {int version = 2}) => {
  'schemaVersion': version,
  'product': 'vuse',
  'exportedAt': '2026-11-07T08:00:00.000Z',
  'sessions': sessions,
};

Map<String, dynamic> jsonOf(LearningSession session) =>
    jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>;

Map<String, dynamic> asV1(LearningSession session) {
  final json = jsonOf(session)
    ..['schemaVersion'] = 1
    ..remove('status')
    ..remove('pinned');
  for (final attempt in (json['attempts'] as List).cast<Map>()) {
    attempt
      ..remove('selfCheck')
      ..remove('disputes');
  }
  return json;
}

LearningSession roundTrip(LearningSession session) =>
    LearningSession.fromJson(jsonOf(session));

Matcher invalid() => throwsA(
  isA<BackupException>().having(
    (error) => error.problem,
    'problem',
    BackupProblem.invalidSession,
  ),
);

void main() {
  final now = fixtureAt(100);

  group('local data from 0.7.0 and earlier', () {
    test('a stored v1 session opens with defaults and is saved as v2', () {
      final v1 = asV1(fixtureChecked());
      final opened = LearningSession.fromJson(v1);
      expect(opened.status, SessionStatus.active);
      expect(opened.pinned, isFalse);
      expect(opened.attempts.single.selfCheck, isNull);
      expect(opened.attempts.single.disputes, isEmpty);
      final saved = opened.toJson();
      expect(saved['schemaVersion'], sessionSchemaVersion);
      expect(saved['status'], 'active');
      expect(canonicalJson(saved), canonicalJson(fixtureChecked().toJson()));
    });

    test('an automatically planned v1 review keeps its date', () {
      final legacy = asV1(fixtureChecked())
        ..['stage'] = 'reviewDue'
        ..['reviewAt'] = '2026-11-09T10:00:00.000Z';
      final opened = LearningSession.fromJson(legacy);
      expect(opened.stage, SessionStage.reviewDue);
      expect(opened.reviewAt, DateTime.utc(2026, 11, 9, 10));
      final restored = decodeBackup(bytesOf(envelope([legacy], version: 1)))
          .sessions
          .single;
      expect(restored.reviewAt, DateTime.utc(2026, 11, 9, 10));
    });

    test('a v1 backup of a session equals the same session stored as v2', () {
      final local = fixtureChecked();
      final incoming = decodeBackup(
        bytesOf(envelope([asV1(local)], version: 1)),
      ).sessions.single;
      expect(
        decideRestore(incoming, jsonEncode(local.toJson())),
        RestoreDecision.identical,
      );
    });

    test('a v1 file cannot carry v2 sessions or v2 stages', () {
      expect(
        () => decodeBackup(
          bytesOf(envelope([jsonOf(fixtureChecked())], version: 1)),
        ),
        invalid(),
      );
      for (final stage in ['saved', 'complete']) {
        final json = asV1(fixtureChecked())..['stage'] = stage;
        expect(
          () => decodeBackup(bytesOf(envelope([json]))),
          invalid(),
          reason: stage,
        );
      }
    });
  });

  group('answers without a check', () {
    test('every answering stage can be saved without a check', () {
      var session = fixtureBase('steps')
          .saveDraft('nil means no error', fixtureAt(1))
          .saveWithoutCheck(fixtureAt(2));
      expect(session.stage, SessionStage.saved);
      expect(session.attempts.single.checkedByAi, isFalse);
      expect(session.nextStage, SessionStage.revision);
      for (final expected in [AttemptKind.revision, AttemptKind.transfer]) {
        session = session
            .continueAfterFeedback(fixtureAt(3))
            .saveDraft('answer for ${expected.name}', fixtureAt(4))
            .saveWithoutCheck(fixtureAt(5));
        expect(session.attempts.last.kind, expected);
        expect(session.stage, SessionStage.saved);
      }
      session = session.continueAfterFeedback(fixtureAt(6));
      expect(session.stage, SessionStage.complete);
      expect(session.status, SessionStatus.finished);
      expect(session.reviewAt, isNull);
      expect(roundTrip(session).toJson(), session.toJson());
      expect(
        decodeBackup(bytesOf(envelope([jsonOf(session)]))).sessions.single
            .toJson(),
        session.toJson(),
      );
    });

    test('a saved answer can still be checked, keeping the comparison', () {
      final compared = fixtureSelfChecked();
      final saved = fixtureBase('later')
          .saveDraft('nil means no error', fixtureAt(1))
          .saveWithoutCheck(fixtureAt(2))
          .recordSelfCheck(compared.attempts.first.selfCheck!, fixtureAt(3));
      final pending = saved.requestCheck(fixtureAt(4));
      expect(pending.stage, SessionStage.awaitingFeedback);
      final answer = pending.attempts.last.text;
      final checked = pending.attachFeedback(
        fixtureFeedback(answer),
        answer,
        fixtureAt(5),
      );
      expect(checked.stage, SessionStage.feedback);
      expect(checked.attempts.single.selfCheck, isNotNull);
      expect(checked.attempts.single.checkedByAi, isTrue);
      expect(checked.nextStage, SessionStage.followUp);
      expect(() => checked.requestCheck(fixtureAt(6)), throwsStateError);
    });

    test('a blank or not yet due answer cannot be saved', () {
      expect(
        () => fixtureBase('blank').saveWithoutCheck(now),
        throwsStateError,
      );
      final planned = fixtureArchived().requestReview(
        DateTime.utc(2100),
        fixtureAt(65),
      );
      expect(
        () => planned
            .saveDraft('too early', fixtureAt(70))
            .saveWithoutCheck(fixtureAt(70)),
        throwsStateError,
      );
    });

    test('self-comparison only marks passages that are in the source', () {
      final saved = fixtureBase('marks')
          .saveDraft('nil means no error', fixtureAt(1))
          .saveWithoutCheck(fixtureAt(2));
      SelfCheck check(String quote) => SelfCheck(
        marks: [SelfCheckMark(quote: quote, mark: SelfMark.different)],
        at: fixtureAt(3),
      );
      expect(
        () => saved.recordSelfCheck(check('not in the passage'), fixtureAt(3)),
        throwsArgumentError,
      );
      expect(
        () => saved.recordSelfCheck(check('  '), fixtureAt(3)),
        throwsArgumentError,
      );
      expect(
        () =>
            fixtureBase('none')
                .recordSelfCheck(check('A nil error'), fixtureAt(3)),
        throwsStateError,
      );
      final marked = saved.recordSelfCheck(check('A nil error'), fixtureAt(3));
      expect(marked.attempts.single.selfCheck!.count(SelfMark.different), 1);
    });
  });

  group('the learner chooses the path', () {
    test('finish keeps the stage and the draft, and resume brings it back', () {
      final draft = fixtureChecked()
          .continueAfterFeedback(fixtureAt(7))
          .saveDraft('half an answer', fixtureAt(8));
      final finished = draft.finish(fixtureAt(9));
      expect(finished.status, SessionStatus.finished);
      expect(finished.stage, SessionStage.followUp);
      expect(finished.draft, 'half an answer');
      expect(finished.resume(fixtureAt(10)).status, SessionStatus.active);
      expect(identical(draft.resume(fixtureAt(10)), draft), isTrue);
    });

    test('next choices follow what the last answer has', () {
      expect(fixtureChecked().nextChoices, {
        SessionStage.explaining,
        SessionStage.followUp,
        SessionStage.revision,
        SessionStage.transfer,
        SessionStage.complete,
      });
      final saved = fixtureBase('nofollow')
          .saveDraft('nil means no error', fixtureAt(1))
          .saveWithoutCheck(fixtureAt(2));
      expect(saved.nextChoices.contains(SessionStage.followUp), isFalse);
      expect(
        () => saved.chooseNext(SessionStage.followUp, fixtureAt(3)),
        throwsStateError,
      );
      final done = saved.chooseNext(SessionStage.complete, fixtureAt(3));
      expect(done.nextChoices, {
        SessionStage.explaining,
        SessionStage.revision,
        SessionStage.transfer,
      });
      expect(fixtureBase('fresh').nextChoices, isEmpty);
      expect(fixturePending().nextChoices, isEmpty);
    });

    test('explaining again adds a second explanation that restores', () {
      final again = fixtureDisputedAgain();
      expect(again.attempts.map((attempt) => attempt.kind), [
        AttemptKind.explanation,
        AttemptKind.explanation,
      ]);
      expect(again.attempts.first.checkedByAi, isTrue);
      expect(again.attempts.last.checkedByAi, isFalse);
      expect(again.feedback, again.attempts.first.feedback);
      final restored = decodeBackup(bytesOf(envelope([jsonOf(again)])))
          .sessions
          .single;
      expect(restored.toJson(), again.toJson());
    });

    test('reviews exist only when the learner asks for one', () {
      final complete = fixtureChecked().chooseNext(
        SessionStage.complete,
        fixtureAt(7),
      );
      expect(complete.reviewAt, isNull);
      expect(complete.stage, SessionStage.complete);
      final at = DateTime.utc(2100, 1, 3);
      final planned = complete.requestReview(at, fixtureAt(8));
      expect(planned.stage, SessionStage.reviewDue);
      expect(planned.reviewAt, at);
      expect(planned.reviewPlanned, isTrue);
      final moved = planned
          .saveDraft('kept', fixtureAt(9))
          .requestReview(at.add(const Duration(days: 1)), fixtureAt(10));
      expect(moved.draft, 'kept');
      expect(moved.reviewAt, at.add(const Duration(days: 1)));
      final stopped = moved.cancelReview(fixtureAt(11));
      expect(stopped.stage, SessionStage.complete);
      expect(stopped.reviewAt, isNull);
      expect(stopped.draft, isEmpty);
      expect(stopped.status, SessionStatus.finished);
      expect(
        () => fixtureBase('x').requestReview(at, fixtureAt(1)),
        throwsStateError,
      );
      expect(() => complete.cancelReview(fixtureAt(1)), throwsStateError);
      final now = DateTime.now().toUtc();
      final dueNow = complete.requestReview(now, now);
      expect(dueNow.reviewIsDue, isTrue);
      expect(dueNow.acceptsAnswer, isTrue);
    });

    test('disputes are set, replaced and cleared per finding', () {
      var session = fixtureChecked();
      session = session.setDispute(1, DisputeMark.disagree, fixtureAt(7));
      session = session.setDispute(0, DisputeMark.unclear, fixtureAt(8));
      session = session.setDispute(1, DisputeMark.unclear, fixtureAt(9));
      expect(session.attempts.last.disputeFor(0), DisputeMark.unclear);
      expect(session.attempts.last.disputeFor(1), DisputeMark.unclear);
      session = session.setDispute(0, null, fixtureAt(10));
      expect(session.attempts.last.disputeFor(0), isNull);
      expect(session.attempts.last.disputes, hasLength(1));
      expect(
        () => session.setDispute(2, DisputeMark.disagree, fixtureAt(11)),
        throwsStateError,
      );
      expect(
        () => fixturePending().setDispute(0, DisputeMark.disagree, now),
        throwsStateError,
      );
    });

    test('finishing keeps a requested review visible and checks reopen', () {
      final planned = fixtureArchived().requestReview(
        DateTime.utc(2100),
        fixtureAt(65),
      );
      expect(planned.finish(fixtureAt(66)).status, SessionStatus.active);
      final pending = fixturePending().finish(fixtureAt(67));
      expect(pending.status, SessionStatus.finished);
      final answer = pending.attempts.last.text;
      final checked = pending.attachFeedback(
        fixtureFeedback(answer),
        answer,
        fixtureAt(68),
      );
      expect(checked.status, SessionStatus.active);
    });

    test('an empty comparison is stored as no comparison', () {
      final compared = fixtureSelfChecked();
      final reopened = fixtureBase('empty')
          .saveDraft('again', fixtureAt(72))
          .saveWithoutCheck(fixtureAt(73));
      final marked = reopened.recordSelfCheck(
        compared.attempts.first.selfCheck!,
        fixtureAt(74),
      );
      expect(marked.attempts.last.checkedBySelf, isTrue);
      final cleared = marked.recordSelfCheck(
        SelfCheck(marks: const [], note: '  ', at: fixtureAt(75)),
        fixtureAt(75),
      );
      expect(cleared.attempts.last.selfCheck, isNull);
    });

    test('pin and archive keep the learning time and Undo keeps status', () {
      final finished = fixtureChecked().finish(fixtureAt(7));
      final archived = finished.archive(fixtureAt(8));
      expect(archived.updatedAt, finished.updatedAt);
      expect(
        archived.unarchive(fixtureAt(9), to: SessionStatus.finished).status,
        SessionStatus.finished,
      );
      expect(
        archived.unarchive(fixtureAt(9), to: SessionStatus.archived).status,
        SessionStatus.active,
      );
      expect(
        finished.setPinned(true, fixtureAt(10)).updatedAt,
        finished.updatedAt,
      );
    });

    test('archive, unarchive and pin', () {
      final pinned = fixtureChecked().setPinned(true, fixtureAt(7));
      expect(pinned.pinned, isTrue);
      final archived = pinned.archive(fixtureAt(8));
      expect(archived.isArchived, isTrue);
      expect(archived.pinned, isFalse);
      expect(archived.unarchive(fixtureAt(9)).status, SessionStatus.active);
      final done = fixtureArchived().archive(fixtureAt(9));
      expect(done.unarchive(fixtureAt(10)).status, SessionStatus.finished);
      expect(done.setPinned(true, fixtureAt(10)).status, SessionStatus.active);
    });
  });

  group('v2 backup validation', () {
    test('states only v2 allows are accepted', () {
      final earlierUnchecked = jsonOf(fixtureReview());
      (earlierUnchecked['attempts'] as List)[1]['feedback'] = null;
      final explainingWithAttempts = jsonOf(
        fixtureChecked().chooseNext(SessionStage.explaining, fixtureAt(7)),
      );
      final sessions = decodeBackup(
        bytesOf(envelope([earlierUnchecked, explainingWithAttempts])),
      ).sessions;
      expect(sessions, hasLength(2));
      expect(sessions.last.stage, SessionStage.explaining);
    });

    test('invalid v2 fields reject the whole file', () {
      Map<String, dynamic> attempt(Map<String, dynamic> json, [int i = 0]) =>
          (json['attempts'] as List)[i] as Map<String, dynamic>;
      final cases =
          <
            String,
            (LearningSession Function(), void Function(Map<String, dynamic>))
          >{
            'unknown status': (
              fixtureChecked,
              (json) => json['status'] = 'paused',
            ),
            'missing status': (fixtureChecked, (json) => json.remove('status')),
            'string pin': (fixtureChecked, (json) => json['pinned'] = 'yes'),
            'self-check quote not in source': (
              fixtureSelfChecked,
              (json) =>
                  (attempt(json)['selfCheck']['marks'] as List).first['quote'] =
                      'invented passage',
            ),
            'unknown self mark': (
              fixtureSelfChecked,
              (json) =>
                  (attempt(json)['selfCheck']['marks'] as List).first['mark'] =
                      'perfect',
            ),
            'extra self-check field': (
              fixtureSelfChecked,
              (json) => attempt(json)['selfCheck']['score'] = 3,
            ),
            'long self-check note': (
              fixtureSelfChecked,
              (json) => attempt(json)['selfCheck']['note'] = 'n' * 1001,
            ),
            'dispute out of range': (
              fixtureDisputedAgain,
              (json) =>
                  (attempt(json)['disputes'] as List).first['finding'] = 2,
            ),
            'duplicate dispute': (
              fixtureDisputedAgain,
              (json) => (attempt(json)['disputes'] as List).add({
                'finding': 1,
                'mark': 'disagree',
              }),
            ),
            'dispute without feedback': (
              fixtureDisputedAgain,
              (json) => attempt(json, 1)['disputes'] = [
                {'finding': 0, 'mark': 'disagree'},
              ],
            ),
            'unknown dispute mark': (
              fixtureDisputedAgain,
              (json) =>
                  (attempt(json)['disputes'] as List).first['mark'] = 'wrong',
            ),
            'saved stage after a checked answer': (
              fixtureChecked,
              (json) => json['stage'] = 'saved',
            ),
            'feedback stage after an unchecked answer': (
              fixtureDisputedAgain,
              (json) => json['stage'] = 'feedback',
            ),
            'follow-up stage after an unchecked answer': (
              fixtureDisputedAgain,
              (json) => json['stage'] = 'followUp',
            ),
            'pending stage on a checked answer': (
              fixtureChecked,
              (json) => json['stage'] = 'awaitingFeedback',
            ),
            'first attempt is not an explanation': (
              fixtureDisputedAgain,
              (json) => attempt(json)['kind'] = 'revision',
            ),
          };
      for (final entry in cases.entries) {
        final json = jsonOf(entry.value.$1());
        entry.value.$2(json);
        expect(
          () => decodeBackup(bytesOf(envelope([json]))),
          invalid(),
          reason: entry.key,
        );
      }
    });

    test('every representative v2 state restores exactly', () {
      final sessions = [...representativeSessions(), ...ownPaceSessions()];
      final restored = decodeBackup(utf8.encode(encodeBackup(sessions, now)))
          .sessions;
      expect(
        restored.map((session) => canonicalJson(session.toJson())),
        sessions.map((session) => canonicalJson(session.toJson())),
      );
      expect(jsonDecode(encodeBackup(sessions, now))['schemaVersion'], 2);
    });
  });
}
