import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/domain/learning_session.dart';

void main() {
  final now = DateTime.utc(2026, 11, 4, 19);
  LearningSession start() => LearningSession(
    id: 'session-1',
    title: 'Go errors',
    goal: 'Explain nil errors',
    source: 'A nil error means no error was returned.',
    transferQuestion: 'What happens when err is not nil?',
    createdAt: now,
    updatedAt: now,
  );

  test('drafts and pending answers survive a JSON persistence round trip', () {
    final draft = start().saveDraft(
      'The function already ran.',
      now,
      helpUsed: true,
    );
    final restored = LearningSession.fromJson(
      jsonDecode(jsonEncode(draft.toJson())) as Map<String, dynamic>,
    );
    expect(restored.draft, draft.draft);
    expect(restored.usedHelp, isTrue);
    final pending = restored.submitExplanation(now);
    final reopened = LearningSession.fromJson(
      jsonDecode(jsonEncode(pending.toJson())) as Map<String, dynamic>,
    );
    expect(reopened.stage, SessionStage.awaitingFeedback);
    expect(reopened.attempts.single.text, draft.draft);
    expect(reopened.attempts.single.usedHelp, isTrue);
    expect(reopened.draft, isEmpty);
  });

  test('marking help used keeps the recency of the session', () {
    final later = now.add(const Duration(hours: 5));
    final typed = start().saveDraft('A first try.', now);
    final helped = typed.saveDraft('A first try.', later, helpUsed: true);
    expect(helped.usedHelp, isTrue);
    expect(helped.draft, 'A first try.');
    expect(helped.updatedAt, now);

    final feedback = start().saveDraft('', now, helpUsed: true);
    expect(feedback.usedHelp, isTrue);
    expect(feedback.updatedAt, now);
  });

  test('a changed draft still moves the session forward', () {
    final later = now.add(const Duration(hours: 5));
    final typed = start().saveDraft('A first try.', now);
    expect(typed.saveDraft('A longer try.', later).updatedAt, later);
    expect(
      typed.saveDraft('A longer try.', later, helpUsed: true).updatedAt,
      later,
    );
  });

  test('stale feedback cannot attach to a different answer', () {
    final pending = start()
        .saveDraft('The function already ran.', now)
        .submitExplanation(now);
    expect(
      () => pending.attachFeedback({'summary': 'ok'}, 'Another answer', now),
      throwsStateError,
    );
    expect(
      pending
          .attachFeedback({'summary': 'ok'}, pending.attempts.last.text, now)
          .stage,
      SessionStage.feedback,
    );
  });

  test(
    'transfer and delayed recall remain separate from immediate revision',
    () {
      var session = start()
          .saveDraft('The function already ran.', now)
          .submitExplanation(now);
      session = session
          .attachFeedback(
            {
              'summary': 'ok',
              'followUp': {'question': 'What does a non-nil error mean?'},
            },
            session.attempts.last.text,
            now,
          )
          .beginFollowUp(now);
      expect(session.stage, SessionStage.followUp);
      for (final answer in [
        'A nil error means no error.',
        'The result is checked after execution.',
        'The error branch runs for a non-nil result.',
      ]) {
        session = session.saveDraft(answer, now).submitPractice(now);
        session = session
            .attachFeedback({'summary': 'ok'}, session.attempts.last.text, now)
            .continueAfterFeedback(now);
      }
      expect(session.attempts.map((attempt) => attempt.kind), [
        AttemptKind.explanation,
        AttemptKind.followUp,
        AttemptKind.revision,
        AttemptKind.transfer,
      ]);
      expect(session.stage, SessionStage.complete);
      expect(session.status, SessionStatus.finished);
      expect(session.reviewAt, isNull);
      expect(
        () => session
            .saveDraft('An immediate repeated answer.', now)
            .submitPractice(now),
        throwsStateError,
      );
      session = session.requestReview(now.add(const Duration(days: 2)), now);
      expect(session.stage, SessionStage.reviewDue);
      expect(session.status, SessionStatus.active);
      expect(
        () => session
            .saveDraft('An immediate repeated answer.', now)
            .submitPractice(now),
        throwsStateError,
      );
      final later = now.add(const Duration(days: 2, minutes: 1));
      session = session
          .saveDraft('The function runs before its result is checked.', later)
          .submitPractice(later);
      expect(session.attempts.last.kind, AttemptKind.delayedReview);
      expect(session.attempts.last.at, later);
    },
  );

  test('blank submissions and unknown persisted versions are rejected', () {
    expect(() => start().submitExplanation(now), throwsStateError);
    expect(() => start().saveDraft('x' * 6001, now), throwsArgumentError);
    expect(
      () => LearningSession.fromJson({
        ...start().toJson(),
        'schemaVersion': sessionSchemaVersion + 1,
      }),
      throwsFormatException,
    );
  });
}
