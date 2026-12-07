import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/design.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/session_screen.dart';

import 'memory_store.dart';

class Checker implements AssessmentService {
  int calls = 0;
  bool fail = false;
  AssessmentFailure? failure;
  Completer<Map<String, dynamic>>? delayed;
  final goals = <String>[];
  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    calls++;
    goals.add(goal);
    if (failure != null) throw failure!;
    if (fail) throw const AssessmentFailure('provider_busy');
    if (delayed != null) return delayed!.future;
    return feedbackFor(source, answer);
  }
}

Map<String, dynamic> feedbackFor(String source, String answer) => {
  'summary': 'This answer can be compared with the passage.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': answer,
      'explanation': 'The passage supports this observation.',
      'evidenceQuote': source,
    },
  ],
  'followUp': {
    'question': 'What does the error value tell you?',
    'purpose': 'Connect the return value to the check.',
  },
};

LearningSession newSession() {
  final now = DateTime.now().toUtc();
  return LearningSession(
    id: 'one',
    title: 'Go errors',
    goal: 'Explain when the function runs.',
    source: 'The function executes before the error result is checked.',
    transferQuestion: 'What if the condition is reversed?',
    createdAt: now,
    updatedAt: now,
  );
}

final en = lookupAppLocalizations(const Locale('en'));

Widget app(Widget home, {double scale = 1}) => VuseApp(
  language: ValueNotifier(const Locale('en')),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

Future<void> answerAndCheck(WidgetTester tester, String answer) async {
  await tester.enterText(find.byKey(const Key('answer-field')), answer);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text('Check my explanation'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'server retry time delays checking without duplicating the saved answer',
    (tester) async {
      final store = MemoryStore();
      final checker = Checker()
        ..failure = AssessmentFailure(
          'provider_busy',
          retryAt: DateTime.now().add(const Duration(seconds: 30)),
        );
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'The function runs first.');
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
        isNull,
      );
      checker.failure = null;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try checking again'));
      await tester.pumpAndSettle();
      expect(checker.calls, 2);
      expect(store.sessions['one']!.attempts, hasLength(1));
      expect(store.sessions['one']!.stage, SessionStage.feedback);
    },
  );
  testWidgets(
    'the real UI completes explanation, follow-up, revision and transfer',
    (tester) async {
      final store = MemoryStore();
      final checker = Checker();
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'The function executes first.');
      await tester.scrollUntilVisible(
        find.text(en.designFeedbackMatches(1)),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(en.designFeedbackMatches(1)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(en.designFeedbackSourceSays),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(en.designFeedbackSourceSays), findsOneWidget);
      await tester.tap(find.text('Answer a question'));
      await tester.pumpAndSettle();
      expect(find.text('What does the error value tell you?'), findsOneWidget);
      await answerAndCheck(
        tester,
        'It tells us whether an error was returned.',
      );
      await tester.tap(find.text('Revise my explanation'));
      await tester.pumpAndSettle();
      await answerAndCheck(
        tester,
        'Execution happens first, then we check its result.',
      );
      await tester.tap(find.text('Try a new example'));
      await tester.pumpAndSettle();
      await answerAndCheck(
        tester,
        'The reversed condition checks success after execution.',
      );
      await tester.tap(find.text(en.sessionWrapUp));
      await tester.pumpAndSettle();
      expect(find.text(en.stageComplete), findsOneWidget);
      expect(find.text('Let it settle.'), findsNothing);
      expect(store.sessions['one']!.stage, SessionStage.complete);
      expect(store.sessions['one']!.isFinished, isTrue);
      expect(store.sessions['one']!.reviewAt, isNull);
      expect(store.sessions['one']!.attempts.map((a) => a.kind), [
        AttemptKind.explanation,
        AttemptKind.followUp,
        AttemptKind.revision,
        AttemptKind.transfer,
      ]);
      expect(checker.goals[1], 'What does the error value tell you?');
      expect(
        store.sessions['one']!.attempts.every((a) => a.feedback != null),
        isTrue,
      );
      final today = DateTime.now();
      await tester.tap(find.text(en.sessionRevisitLater));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.revisitInTwoDays));
      await tester.pumpAndSettle();
      expect(find.text('Let it settle.'), findsOneWidget);
      expect(store.sessions['one']!.stage, SessionStage.reviewDue);
      expect(
        store.sessions['one']!.reviewAt,
        DateTime(today.year, today.month, today.day + 2).toUtc(),
      );
      expect(
        store.sessions['one']!.reviewAt!.difference(DateTime.now()).inHours,
        greaterThanOrEqualTo(24),
      );
    },
  );

  testWidgets(
    'a failed request can be retried after reopening without duplicate attempts',
    (tester) async {
      final store = MemoryStore();
      final checker = Checker()..fail = true;
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'The function has already executed.');
      expect(store.sessions['one']!.stage, SessionStage.awaitingFeedback);
      await tester.pumpWidget(const SizedBox.shrink());
      checker.fail = false;
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: store.sessions['one']!,
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await tester.tap(find.text('Try checking again'));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.attempts, hasLength(1));
      expect(store.sessions['one']!.stage, SessionStage.feedback);
      expect(checker.calls, 2);
    },
  );

  testWidgets('Android back flushes a draft before returning to the library', (
    tester,
  ) async {
    final store = MemoryStore();
    await store.save(newSession());
    await tester.pumpWidget(app(VuseHome(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'Unsaved newest words.',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(find.byTooltip(en.settings), findsOneWidget);
    expect(find.text(en.continueAction), findsOneWidget);
    expect(store.sessions['one']!.draft, 'Unsaved newest words.');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved newest words.'), findsOneWidget);
  });

  testWidgets('disk errors stop inference and remain visible', (tester) async {
    final store = MemoryStore()..failWrites = true;
    final checker = Checker();
    await tester.pumpWidget(
      app(
        SessionScreen(
          initialSession: newSession(),
          store: store,
          assessmentService: checker,
        ),
      ),
    );
    await answerAndCheck(tester, 'The function executes first.');
    expect(checker.calls, 0);
    await tester.scrollUntilVisible(
      find.text('Changes have not been saved on this device.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Changes have not been saved on this device.'),
      findsOneWidget,
    );
    store.failWrites = false;
    await tester.tap(find.text('Try checking again'));
    await tester.pumpAndSettle();
    expect(checker.calls, 1);
    expect(store.sessions['one']!.attempts, hasLength(1));
  });

  testWidgets('a check from a closed screen cannot overwrite a newer attempt', (
    tester,
  ) async {
    final store = MemoryStore();
    final checker = Checker()..delayed = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      app(
        SessionScreen(
          initialSession: newSession(),
          store: store,
          assessmentService: checker,
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'The function executes first.',
    );
    await tester.pump();
    await tester.tap(find.text('Check my explanation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(const SizedBox.shrink());
    final pending = store.sessions['one']!;
    final newer = pending
        .attachFeedback(
          feedbackFor(pending.source, pending.attempts.last.text),
          pending.attempts.last.text,
          DateTime.now(),
        )
        .continueAfterFeedback(DateTime.now());
    await store.save(newer);
    checker.delayed!.complete(
      feedbackFor(pending.source, pending.attempts.last.text),
    );
    await tester.pump();
    expect(store.sessions['one']!.stage, SessionStage.followUp);
  });

  testWidgets(
    'small screens with large text and keyboard insets have no overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      final store = MemoryStore();
      await tester.pumpWidget(
        app(
          SessionScreen(initialSession: newSession(), store: store),
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getBottomRight(find.byType(FilledButton).last).dy,
        lessThanOrEqualTo(460),
      );
      await tester.pumpWidget(app(VuseHome(store: store), scale: 1.3));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'lifecycle saves cannot roll back a transition that is still writing',
    (tester) async {
      final store = MemoryStore();
      final checker = Checker();
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'Execution happens first.');
      final gate = Completer<void>();
      store.writeGate = gate;
      await tester.tap(find.text('Answer a question'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      gate.complete();
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.stage, SessionStage.followUp);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );

  testWidgets(
    'opening previous attempts marks the current recall as assisted',
    (tester) async {
      final store = MemoryStore();
      final checker = Checker();
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'Execution happens first.');
      await tester.tap(find.text('Answer a question'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Attempt history'));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.usedHelp, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await answerAndCheck(tester, 'The result indicates success or an error.');
      expect(store.sessions['one']!.attempts.last.usedHelp, isTrue);
    },
  );

  testWidgets(
    'reading the source during feedback marks the next answer as assisted',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemoryStore();
      final checker = Checker();
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: newSession(),
            store: store,
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'Execution happens first.');
      expect(store.sessions['one']!.stage, SessionStage.feedback);
      await tester.tap(find.text(en.designFeedbackChecked));
      await tester.pumpAndSettle();
      expect(find.text(en.backToLearning), findsOneWidget);
      expect(store.sessions['one']!.usedHelp, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.continueAnswer));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.stage, SessionStage.followUp);
      expect(find.text(en.helpUsedNotice), findsOneWidget);
      await answerAndCheck(tester, 'The result indicates success or an error.');
      expect(store.sessions['one']!.attempts.first.usedHelp, isFalse);
      expect(store.sessions['one']!.attempts.last.usedHelp, isTrue);
    },
  );

  testWidgets(
    'reading the source while the review waits marks the review as assisted',
    (tester) async {
      final now = DateTime.now().toUtc();
      var session = newSession();
      for (final text in ['First.', 'Second.', 'Third.', 'Fourth.']) {
        session = session.saveDraft(text, now);
        session = session.stage == SessionStage.explaining
            ? session.submitExplanation(now)
            : session.submitPractice(now);
        session = session
            .attachFeedback(feedbackFor(session.source, text), text, now)
            .continueAfterFeedback(now);
      }
      expect(session.stage, SessionStage.complete);
      session = session.requestReview(now.add(const Duration(days: 2)), now);
      expect(session.stage, SessionStage.reviewDue);
      expect(session.reviewIsDue, isFalse);
      final store = MemoryStore()..sessions[session.id] = session;
      await tester.pumpWidget(
        app(SessionScreen(initialSession: session, store: store)),
      );
      await tester.pumpAndSettle();
      expect(find.text(en.reviewWaitHeadline), findsOneWidget);
      await tester.tap(find.byTooltip(en.readSourceAgain));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.usedHelp, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final due = store.sessions['one']!.reviewAt!.add(
        const Duration(minutes: 1),
      );
      final reviewed = store.sessions['one']!
          .saveDraft('From memory.', due)
          .submitPractice(due);
      expect(reviewed.attempts.last.kind, AttemptKind.delayedReview);
      expect(reviewed.attempts.last.usedHelp, isTrue);
    },
  );

  testWidgets(
    'claims with repeated and overlapping quotes get stable numbers',
    (tester) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const answer = 'It runs first. It runs first, then it checks.';
      final now = DateTime.now().toUtc();
      final feedback = <String, dynamic>{
        'summary': 'Two claims repeat and two overlap.',
        'findings': [
          {
            'kind': 'revise',
            'answerQuote': 'then it checks',
            'explanation': 'Fourth claim.',
            'evidenceQuote': 'The function executes',
          },
          {
            'kind': 'revise',
            'answerQuote': 'It runs first',
            'explanation': 'First claim.',
            'evidenceQuote': 'before the error result',
          },
          {
            'kind': 'unverified',
            'answerQuote': 'It runs first',
            'explanation': 'Second claim.',
            'evidenceQuote': '',
          },
          {
            'kind': 'revise',
            'answerQuote': 'first, then it',
            'explanation': 'Third claim.',
            'evidenceQuote': 'is checked',
          },
          {
            'kind': 'unverified',
            'answerQuote': 'words the answer never used',
            'explanation': 'Unplaced claim.',
            'evidenceQuote': '',
          },
        ],
        'followUp': {'question': 'What runs first?', 'purpose': 'Order.'},
      };
      final session = newSession()
          .saveDraft(answer, now)
          .submitExplanation(now)
          .attachFeedback(feedback, answer, now);
      final store = MemoryStore()..sessions[session.id] = session;
      Finder claim(int number) => find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == en.designFeedbackClaim(number),
      );
      void expectNumbers() {
        expect(tester.takeException(), isNull);
        for (final (number, explanation, kind) in [
          (1, 'First claim.', FindingKind.revisit),
          (2, 'Second claim.', FindingKind.unverified),
          (3, 'Third claim.', FindingKind.revisit),
          (4, 'Fourth claim.', FindingKind.revisit),
        ]) {
          expect(claim(number), findsOneWidget, reason: '$number');
          expect(
            find.descendant(
              of: claim(number),
              matching: find.text(explanation),
            ),
            findsOneWidget,
            reason: '$number',
          );
          expect(
            tester
                .widget<KindLabel>(
                  find.descendant(
                    of: claim(number),
                    matching: find.byType(KindLabel),
                  ),
                )
                .kind,
            kind,
          );
        }
        expect(claim(5), findsNothing);
        expect(
          tester
              .widgetList<KindLabel>(find.byType(KindLabel))
              .map((label) => label.number),
          unorderedEquals([1, 2, 3, 4, null]),
        );
        expect(find.text('Unplaced claim.'), findsOneWidget);
      }

      await tester.pumpWidget(
        app(SessionScreen(initialSession: session, store: store)),
      );
      await tester.pumpAndSettle();
      expectNumbers();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        app(
          SessionScreen(initialSession: store.sessions['one']!, store: store),
        ),
      );
      await tester.pumpAndSettle();
      expectNumbers();
    },
  );

  testWidgets('a pending failed answer can be edited and resubmitted', (
    tester,
  ) async {
    final store = MemoryStore();
    final checker = Checker()..fail = true;
    await tester.pumpWidget(
      app(
        SessionScreen(
          initialSession: newSession(),
          store: store,
          assessmentService: checker,
        ),
      ),
    );
    await answerAndCheck(tester, 'nil');
    await tester.tap(find.byTooltip('Attempt history'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Edit this answer'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Edit this answer'));
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.stage, SessionStage.explaining);
    expect(store.sessions['one']!.attempts, isEmpty);
    checker.fail = false;
    await tester.scrollUntilVisible(
      find.byKey(const Key('answer-field')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await answerAndCheck(
      tester,
      'The function has executed before this check.',
    );
    expect(
      store.sessions['one']!.attempts.single.text,
      'The function has executed before this check.',
    );
    expect(store.sessions['one']!.attempts.single.usedHelp, isTrue);
  });
}
