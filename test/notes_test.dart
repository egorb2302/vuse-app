import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/design.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/self_check_screen.dart';
import 'package:vuse/ui/session_screen.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';

const source =
    'A nil error means no error was returned. A non-nil error describes the failure, and the caller decides what to do next.';
const first = 'A nil error means no error was returned.';

final en = lookupAppLocalizations(const Locale('en'));

Map<String, dynamic> feedbackFor(String answer) => {
  'summary': 'This answer can be compared with the passage.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': answer,
      'explanation': 'The passage supports this observation.',
      'evidenceQuote': first,
    },
  ],
  'followUp': {
    'question': 'What does a non-nil error tell you?',
    'purpose': 'Connect the error value to the next step.',
  },
};

const groupedAnswer =
    'A nil error means no error. The caller decides what to do next. Errors are always logged.';

Map<String, dynamic> groupedFeedback() => {
  'summary': 'Most of this matches the passage.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': 'The caller decides what to do next.',
      'explanation': 'The passage says the caller decides.',
      'evidenceQuote': 'the caller decides what to do next',
    },
    {
      'kind': 'revise',
      'answerQuote': 'A nil error means no error.',
      'explanation': 'Close. The passage says no error was returned.',
      'evidenceQuote': first,
    },
    {
      'kind': 'unverified',
      'answerQuote': 'Errors are always logged.',
      'explanation': 'The passage does not mention logging.',
      'evidenceQuote': '',
    },
  ],
  'followUp': {
    'question': 'What does a non-nil error tell you?',
    'purpose': 'Connect the error value to the next step.',
  },
};

LearningSession base() {
  final now = DateTime.now().toUtc();
  return LearningSession(
    id: 'one',
    title: 'Go errors',
    goal: 'Explain what a nil error tells you.',
    source: source,
    transferQuestion: 'What changes when the error is not nil?',
    createdAt: now,
    updatedAt: now,
  );
}

LearningSession savedSession([String text = 'nil means nothing failed']) {
  final now = DateTime.now().toUtc();
  return base().saveDraft(text, now).saveWithoutCheck(now);
}

LearningSession checkedSession([String text = 'nil means nothing failed']) {
  final now = DateTime.now().toUtc();
  return base()
      .saveDraft(text, now)
      .submitExplanation(now)
      .attachFeedback(feedbackFor(text), text, now);
}

LearningSession groupedSession() {
  final now = DateTime.now().toUtc();
  return base()
      .saveDraft(groupedAnswer, now)
      .submitExplanation(now)
      .attachFeedback(groupedFeedback(), groupedAnswer, now);
}

LearningSession transferSaved() {
  final now = DateTime.now().toUtc();
  return savedSession()
      .chooseNext(SessionStage.transfer, now)
      .saveDraft('An empty file open returns nil', now)
      .saveWithoutCheck(now);
}

final day1 = DateTime.utc(2026, 10, 20, 10);
final day2 = DateTime.utc(2026, 10, 24, 10);
final day3 = DateTime.utc(2026, 11, 1, 10);

const olderExplanation = 'nil is just an empty value';
const earlierExplanation = 'A nil error means the call worked';
const reviewAnswer = 'From memory: nil means nothing went wrong';

LearningSession reviewedSession({required bool checked}) {
  var session = base()
      .saveDraft(olderExplanation, day1)
      .saveWithoutCheck(day1)
      .chooseNext(SessionStage.explaining, day1)
      .saveDraft(earlierExplanation, day2);
  session = checked
      ? session
            .submitExplanation(day2)
            .attachFeedback(
              feedbackFor(earlierExplanation),
              earlierExplanation,
              day2,
            )
      : session.saveWithoutCheck(day2);
  session = session
      .requestReview(day3.subtract(const Duration(hours: 1)), day3)
      .saveDraft(reviewAnswer, day3);
  return checked
      ? session
            .submitPractice(day3)
            .attachFeedback(feedbackFor(reviewAnswer), reviewAnswer, day3)
      : session.saveWithoutCheck(day3);
}

Widget app(Widget home, {double scale = 1, String language = 'en'}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

class Host extends StatelessWidget {
  const Host(this.screen, {super.key});
  final Widget screen;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => screen),
        ),
        child: const Text('open'),
      ),
    ),
  );
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void small(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<MemoryStore> open(WidgetTester tester, LearningSession session) async {
  final store = MemoryStore()..sessions[session.id] = session;
  await tester.pumpWidget(
    app(Host(SessionScreen(initialSession: session, store: store))),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return store;
}

Future<void> menu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip(en.sessionMore));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Finder inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Set<String> sheetChoices(WidgetTester tester) => {
  for (final stage in SessionStage.values)
    if (find.byKey(Key('next-${stage.name}')).evaluate().isNotEmpty) stage.name,
};

Finder card(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate(
    (widget) => widget.runtimeType.toString() == '_ClaimCard',
  ),
);

Finder control(String text) => find.descendant(
  of: card(text),
  matching: find.byKey(const Key('dispute-control')),
);

Future<void> markClaim(WidgetTester tester, String text, String choice) async {
  await tester.scrollUntilVisible(
    control(text),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(control(text));
  await tester.pumpAndSettle();
  await tester.tap(inSheet(choice));
  await tester.pumpAndSettle();
}

List<(int, DisputeMark)> disputes(MemoryStore store) => [
  for (final dispute in store.sessions['one']!.attempts.last.disputes)
    (dispute.finding, dispute.mark),
];

void main() {
  testWidgets('the next-step sheet lists the other steps for each result', (
    tester,
  ) async {
    tall(tester);
    for (final (session, primary, expected) in [
      (
        savedSession(),
        en.continueRevise,
        {'explaining', 'transfer', 'complete'},
      ),
      (
        checkedSession(),
        en.continueAnswer,
        {'explaining', 'revision', 'transfer', 'complete'},
      ),
      (
        transferSaved(),
        en.sessionWrapUp,
        {'explaining', 'revision', 'transfer'},
      ),
    ]) {
      await open(tester, session);
      expect(find.text(primary), findsOneWidget);
      expect(find.byKey(const Key('finish-for-now')), findsOneWidget);
      await tester.tap(find.byKey(const Key('choose-step')));
      await tester.pumpAndSettle();
      expect(find.text(en.sessionChooseStepBody), findsOneWidget);
      expect(sheetChoices(tester), expected, reason: primary);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('a step from the sheet is saved and opens that step', (
    tester,
  ) async {
    tall(tester);
    final store = await open(tester, savedSession());
    await tester.tap(find.byKey(const Key('choose-step')));
    await tester.pumpAndSettle();
    expect(inSheet(en.nextTransferBody), findsOneWidget);
    await tester.tap(find.byKey(const Key('next-transfer')));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(session.stage, SessionStage.transfer);
    expect(session.isActive, isTrue);
    expect(session.attempts, hasLength(1));
    expect(find.text(en.stageTransfer), findsOneWidget);
    expect(find.byKey(const Key('answer-field')), findsOneWidget);
  });

  testWidgets('Done for now from the sheet, then another step from the end', (
    tester,
  ) async {
    tall(tester);
    final store = await open(tester, checkedSession());
    await tester.tap(find.byKey(const Key('choose-step')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('next-complete')));
    await tester.pumpAndSettle();
    var session = store.sessions['one']!;
    expect(session.stage, SessionStage.complete);
    expect(session.isFinished, isTrue);
    expect(find.text(en.completeAnotherStep), findsOneWidget);
    for (final stage in ['explaining', 'revision', 'transfer']) {
      expect(find.byKey(Key('complete-$stage')), findsOneWidget);
    }
    expect(find.byKey(const Key('complete-complete')), findsNothing);
    expect(find.byKey(const Key('complete-followUp')), findsNothing);
    expect(find.textContaining('!'), findsNothing);
    await tester.tap(find.byKey(const Key('complete-revision')));
    await tester.pumpAndSettle();
    session = store.sessions['one']!;
    expect(session.stage, SessionStage.revision);
    expect(session.isActive, isTrue);
    expect(find.text(en.stageRevision), findsOneWidget);
  });

  testWidgets('Today in the revisit sheet makes the review due at once', (
    tester,
  ) async {
    tall(tester);
    final store = await open(tester, savedSession());
    await menu(tester, en.sessionRevisitLater);
    expect(inSheet(en.revisitToday), findsOneWidget);
    expect(inSheet(en.revisitTomorrow), findsOneWidget);
    expect(inSheet(en.revisitPickDate), findsOneWidget);
    await tester.tap(inSheet(en.revisitToday));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(session.stage, SessionStage.reviewDue);
    expect(session.reviewAt!.isAfter(DateTime.now().toUtc()), isFalse);
    expect(session.reviewIsDue, isTrue);
    expect(find.text(en.reviewWaitHeadline), findsNothing);
    expect(find.byKey(const Key('answer-field')), findsOneWidget);
    expect(find.text(en.reviewQuestion), findsOneWidget);
  });

  testWidgets('Today from a planned review keeps the started answer', (
    tester,
  ) async {
    tall(tester);
    final now = DateTime.now().toUtc();
    final planned = savedSession()
        .requestReview(now.subtract(const Duration(minutes: 1)), now)
        .saveDraft('Started from memory', now)
        .requestReview(now.add(const Duration(days: 3)), now);
    final store = await open(tester, planned);
    expect(find.text(en.reviewWaitHeadline), findsOneWidget);
    await tester.tap(find.byKey(const Key('change-date')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(en.revisitToday));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(session.reviewIsDue, isTrue);
    expect(session.draft, 'Started from memory');
    expect(find.text('Started from memory'), findsOneWidget);
  });

  testWidgets('marks on grouped findings use the stored finding index', (
    tester,
  ) async {
    tall(tester);
    final handle = tester.ensureSemantics();
    final store = await open(tester, groupedSession());
    expect(find.text(en.disputePrivate), findsOneWidget);
    expect(find.byKey(const Key('dispute-control')), findsNWidgets(2));

    await markClaim(
      tester,
      en.quoted('A nil error means no error.'),
      en.disputeDisagree,
    );
    expect(disputes(store), [(1, DisputeMark.disagree)]);
    expect(find.text(en.disputeMarked(en.disputeDisagree)), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('dispute-mark')),
        matching: find.byType(KindMark),
      ),
      findsNothing,
    );

    await markClaim(tester, 'Errors are always logged.', en.disputeUnclear);
    expect(disputes(store), [
      (1, DisputeMark.disagree),
      (2, DisputeMark.unclear),
    ]);

    await tester.scrollUntilVisible(
      find.text(en.designFeedbackMatches(1)),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(en.designFeedbackMatches(1)));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(en.disputeActionClaim(en.disputeAction, 2)),
      findsOneWidget,
    );
    await markClaim(
      tester,
      en.quoted('The caller decides what to do next.'),
      en.disputeUnclear,
    );
    expect(disputes(store), [
      (0, DisputeMark.unclear),
      (1, DisputeMark.disagree),
      (2, DisputeMark.unclear),
    ]);

    await markClaim(
      tester,
      en.quoted('A nil error means no error.'),
      en.disputeUnclear,
    );
    expect(disputes(store), [
      (0, DisputeMark.unclear),
      (1, DisputeMark.unclear),
      (2, DisputeMark.unclear),
    ]);
    expect(find.text(en.disputeMarked(en.disputeDisagree)), findsNothing);
    expect(
      find.descendant(
        of: card(en.quoted('A nil error means no error.')),
        matching: find.text(en.disputeChange),
      ),
      findsOneWidget,
    );

    await markClaim(
      tester,
      en.quoted('A nil error means no error.'),
      en.disputeClear,
    );
    expect(disputes(store), [
      (0, DisputeMark.unclear),
      (2, DisputeMark.unclear),
    ]);
    expect(
      find.descendant(
        of: card(en.quoted('A nil error means no error.')),
        matching: find.text(en.disputeAction),
      ),
      findsOneWidget,
    );
    final session = store.sessions['one']!;
    expect(session.stage, SessionStage.feedback);
    expect(session.attempts.single.feedback, groupedFeedback());
    handle.dispose();
  });

  testWidgets('older attempts show marks read-only in the attempt history', (
    tester,
  ) async {
    tall(tester);
    await open(tester, fixtureDisputedAgain());
    expect(find.byKey(const Key('dispute-control')), findsNothing);
    await tester.tap(find.byTooltip(en.attemptHistory));
    await tester.pumpAndSettle();
    expect(find.text(en.attemptExplanation), findsNWidgets(2));
    await tester.tap(find.text(en.attemptExplanation).last);
    await tester.pumpAndSettle();
    expect(find.text(en.disputeMarked(en.disputeUnclear)), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text(en.disputeMarked(en.disputeUnclear)),
        matching: find.byType(LearnerChip),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('dispute-control')), findsNothing);
  });

  testWidgets(
    'What stayed sets the latest explanation beside a checked review',
    (tester) async {
      tall(tester);
      final session = reviewedSession(checked: true);
      expect(session.stage, SessionStage.feedback);
      await open(tester, session);
      final stayed = find.byKey(const Key('what-stayed'));
      expect(find.text(en.whatStayedTitle), findsOneWidget);
      expect(stayed, findsOneWidget);
      Finder inside(String text) =>
          find.descendant(of: stayed, matching: find.text(text));
      String date(DateTime value) => const DefaultMaterialLocalizations()
          .formatShortMonthDay(value.toLocal());
      expect(inside(en.whatStayedEarlier(date(day2))), findsOneWidget);
      expect(inside(earlierExplanation), findsOneWidget);
      expect(inside(en.whatStayedNow(date(day3))), findsOneWidget);
      expect(inside(reviewAnswer), findsOneWidget);
      expect(find.text(olderExplanation), findsNothing);
      expect(find.text(en.whatStayedBody), findsOneWidget);
      expect(
        find.descendant(of: stayed, matching: find.byType(KindMark)),
        findsNothing,
      );
      expect(
        tester.getRect(stayed).bottom,
        lessThan(
          tester
              .getRect(
                find.text('This answer can be compared with the passage'),
              )
              .top,
        ),
      );
    },
  );

  testWidgets('What stayed also works when nothing was checked', (
    tester,
  ) async {
    tall(tester);
    final session = reviewedSession(checked: false);
    expect(session.stage, SessionStage.saved);
    expect(session.attempts.any((attempt) => attempt.checkedByAi), isFalse);
    await open(tester, session);
    final stayed = find.byKey(const Key('what-stayed'));
    expect(stayed, findsOneWidget);
    expect(
      find.descendant(of: stayed, matching: find.text(earlierExplanation)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stayed, matching: find.text(reviewAnswer)),
      findsOneWidget,
    );
    expect(find.text(reviewAnswer), findsOneWidget);
    expect(find.text(en.yourAnswer), findsNothing);
    expect(find.text(en.whatStayedBody), findsOneWidget);
  });

  testWidgets('What stayed is only shown after a review', (tester) async {
    tall(tester);
    await open(tester, checkedSession());
    expect(find.byKey(const Key('what-stayed')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, savedSession());
    expect(find.byKey(const Key('what-stayed')), findsNothing);
    expect(find.text(en.yourAnswer), findsOneWidget);
  });

  testWidgets('the next-step sheet and What stayed fit 320 dp at 2.0x', (
    tester,
  ) async {
    small(tester);
    for (final session in [
      reviewedSession(checked: false),
      reviewedSession(checked: true),
    ]) {
      final store = MemoryStore()..sessions['one'] = session;
      await tester.pumpWidget(
        app(SessionScreen(initialSession: session, store: store), scale: 2.0),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('what-stayed')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('choose-step')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(BottomSheet), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('next-explaining')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('next-explaining')));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.stage, SessionStage.explaining);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    final done = checkedSession().chooseNext(
      SessionStage.complete,
      DateTime.now().toUtc(),
    );
    await tester.pumpWidget(
      app(
        SessionScreen(initialSession: done, store: MemoryStore()),
        scale: 2.0,
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('complete-transfer')), findsOneWidget);
  });

  testWidgets('the next-step sheet and What stayed read right to left', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = reviewedSession(checked: false);
    final store = MemoryStore()..sessions['one'] = session;
    await tester.pumpWidget(
      app(
        SessionScreen(initialSession: session, store: store),
        language: 'ar',
        scale: 1.3,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final stayed = find.byKey(const Key('what-stayed'));
    await tester.scrollUntilVisible(
      stayed,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(Directionality.of(tester.element(stayed)), TextDirection.rtl);
    expect(
      find.descendant(of: stayed, matching: find.text(reviewAnswer)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('choose-step')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final tile = find.byKey(const Key('next-explaining'));
    expect(Directionality.of(tester.element(tile)), TextDirection.rtl);
    final icon = tester.getRect(
      find.descendant(of: tile, matching: find.byType(Icon)),
    );
    expect(icon.center.dx, greaterThan(tester.getRect(tile).center.dx));
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.stage, SessionStage.explaining);
    expect(tester.takeException(), isNull);
  });
}
