import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/topics.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/design.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/self_check_screen.dart';
import 'package:vuse/ui/session_screen.dart';

import 'memory_store.dart';
import 'settings_nav.dart';

const source =
    'A nil error means no error was returned. A non-nil error describes the failure, and the caller decides what to do next.';
const first = 'A nil error means no error was returned.';
const second =
    'A non-nil error describes the failure, and the caller decides what to do next.';

final en = lookupAppLocalizations(const Locale('en'));

class Checker implements AssessmentService {
  int calls = 0;
  AssessmentFailure? failure;
  final audiences = <String?>[];

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    calls++;
    audiences.add(audience);
    if (failure != null) throw failure!;
    return feedbackFor(answer);
  }
}

class RecordingStore extends MemoryStore {
  final saved = <LearningSession>[];

  @override
  Future<void> save(LearningSession session) async {
    await super.save(session);
    saved.add(session);
  }

  @override
  Future<bool> update(LearningSession session) async {
    final updated = await super.update(session);
    if (updated) saved.add(session);
    return updated;
  }
}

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

LearningSession plannedReview({String draft = ''}) {
  final now = DateTime.now().toUtc();
  var session = savedSession().requestReview(
    now.subtract(const Duration(minutes: 1)),
    now,
  );
  if (draft.isNotEmpty) session = session.saveDraft(draft, now);
  return session.requestReview(now.add(const Duration(days: 3)), now);
}

DateTime localDay(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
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

Future<void> open(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(app(Host(screen)));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> answerAndCheck(WidgetTester tester, String answer) async {
  await tester.enterText(find.byKey(const Key('answer-field')), answer);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(en.checkMyExplanation));
  await tester.pumpAndSettle();
}

Future<void> menu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip(en.sessionMore));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Finder inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Finder inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

Future<void> markPassage(WidgetTester tester, int index, String choice) async {
  await tester.tap(find.byKey(Key('passage-$index')));
  await tester.pumpAndSettle();
  await tester.tap(inSheet(choice));
  await tester.pumpAndSettle();
}

void main() {
  test('source passages are exact, trimmed and keep code lines whole', () {
    const text =
        'First idea. Second idea?\n\n  if (err != nil) { return err. }\nfmt.Println("a. b")\n最初の文。次の文。\nالخطأ فارغ. هل هذا واضح؟ نعم';
    final passages = selfCheckPassages(text);
    final parts = [for (final range in passages) range.textInside(text)];
    expect(parts, [
      'First idea.',
      'Second idea?',
      'if (err != nil) { return err. }',
      'fmt.Println("a. b")',
      '最初の文。',
      '次の文。',
      'الخطأ فارغ.',
      'هل هذا واضح؟',
      'نعم',
    ]);
    for (final part in parts) {
      expect(text.contains(part), isTrue);
      expect(part, part.trim());
    }
    final long = List.filled(400, 'word').join(' ');
    final chunks = [
      for (final range in selfCheckPassages(long)) range.textInside(long),
    ];
    expect(chunks.length, greaterThan(1));
    for (final chunk in chunks) {
      expect(chunk.length, lessThanOrEqualTo(selfCheckMaxQuote));
      expect(long.contains(chunk), isTrue);
    }
    expect(chunks.join(' '), long);
    expect(
      [for (final range in selfCheckPassages(source)) range.textInside(source)],
      [first, second],
    );
  });

  test('prose with inline code is split into sentences', () {
    for (final topic in preparedTopics) {
      final passages = [
        for (final range in selfCheckPassages(topic.source))
          range.textInside(topic.source),
      ];
      expect(passages.length, greaterThan(2), reason: topic.title);
      for (final part in passages) {
        expect(topic.source.contains(part), isTrue);
      }
    }
    for (final line in [
      'print("Saved. Restart the app")',
      'const label = isOk() ? Saved : Failed',
    ]) {
      expect(
        [for (final range in selfCheckPassages(line)) range.textInside(line)],
        [line],
        reason: line,
      );
    }
    const nil =
        'In the example if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() executes first and returns an error value. If err is nil, no error was returned.';
    expect(
      [for (final range in selfCheckPassages(nil)) range.textInside(nil)],
      [
        'In the example if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() executes first and returns an error value.',
        'If err is nil, no error was returned.',
      ],
    );
  });

  testWidgets('an answer can be saved without a check and continued', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore();
    final checker = Checker();
    await open(
      tester,
      SessionScreen(
        initialSession: base(),
        store: store,
        assessmentService: checker,
      ),
    );
    expect(find.text(en.sessionSaveWithoutCheck), findsNothing);
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'nil means nothing failed',
    );
    await tester.pump();
    await tester.tap(find.text(en.sessionSaveWithoutCheck));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(session.stage, SessionStage.saved);
    expect(session.draft, isEmpty);
    expect(session.attempts.single.text, 'nil means nothing failed');
    expect(session.attempts.single.checkedByAi, isFalse);
    expect(checker.calls, 0);
    expect(find.textContaining('Saved without a check ·'), findsOneWidget);
    expect(find.text('nil means nothing failed'), findsOneWidget);
    expect(find.text(en.sessionCompare), findsOneWidget);
    expect(find.text(en.sessionCheckWithAi), findsOneWidget);
    expect(find.text(en.designFeedbackFinish), findsOneWidget);
    await tester.tap(find.text(en.continueRevise));
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.stage, SessionStage.revision);
    expect(find.text(en.stageRevision), findsOneWidget);
    expect(find.byKey(const Key('answer-field')), findsOneWidget);
  });

  testWidgets('a saved answer can be checked with AI later', (tester) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = savedSession();
    final checker = Checker();
    await open(
      tester,
      SessionScreen(
        initialSession: store.sessions['one']!,
        store: store,
        assessmentService: checker,
      ),
    );
    await tester.tap(find.text(en.sessionCheckWithAi));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(checker.calls, 1);
    expect(session.stage, SessionStage.feedback);
    expect(session.attempts, hasLength(1));
    expect(session.attempts.single.checkedByAi, isTrue);
    expect(find.text(en.designFeedbackChecked), findsOneWidget);
    expect(find.text(en.continueAnswer), findsOneWidget);
  });

  testWidgets(
    'a failed check can be kept without a check in one write and keeps a comparison',
    (tester) async {
      tall(tester);
      final now = DateTime.now().toUtc();
      final compared = savedSession().recordSelfCheck(
        SelfCheck(
          marks: const [SelfCheckMark(quote: first, mark: SelfMark.covered)],
          note: 'Mine.',
          at: now,
        ),
        now,
      );
      final store = RecordingStore()..sessions['one'] = compared;
      final checker = Checker()
        ..failure = const AssessmentFailure('provider_busy', spent: false);
      await open(
        tester,
        SessionScreen(
          initialSession: compared,
          store: store,
          assessmentService: checker,
        ),
      );
      await tester.tap(find.text(en.sessionCheckWithAi));
      await tester.pumpAndSettle();
      expect(store.sessions['one']!.stage, SessionStage.awaitingFeedback);
      expect(find.text(en.checkFailedNotCounted(en.errorBusy)), findsOneWidget);
      store.saved.clear();
      await tester.tap(find.byKey(const Key('keep-without-check')));
      await tester.pumpAndSettle();
      expect(store.saved.map((session) => session.stage), [SessionStage.saved]);
      final session = store.sessions['one']!;
      expect(session.attempts, hasLength(1));
      expect(session.attempts.single.text, 'nil means nothing failed');
      expect(session.attempts.single.checkedByAi, isFalse);
      expect(session.attempts.single.selfCheck!.note, 'Mine.');
      expect(session.attempts.single.selfCheck!.marks.single.quote, first);
      expect(find.text(en.checkFailedNotCounted(en.errorBusy)), findsNothing);
      expect(find.textContaining('Saved without a check ·'), findsOneWidget);
      expect(find.text(en.sessionCoveredCount(1)), findsOneWidget);
    },
  );

  testWidgets('the first failed check of a new answer can be kept too', (
    tester,
  ) async {
    tall(tester);
    final store = RecordingStore();
    final checker = Checker()
      ..failure = const AssessmentFailure('provider_busy');
    await open(
      tester,
      SessionScreen(
        initialSession: base(),
        store: store,
        assessmentService: checker,
      ),
    );
    await answerAndCheck(tester, 'nil means no error');
    expect(find.text(en.errorBusy), findsOneWidget);
    store.saved.clear();
    await tester.tap(find.byKey(const Key('keep-without-check')));
    await tester.pumpAndSettle();
    expect(store.saved.map((session) => session.stage), [SessionStage.saved]);
    expect(store.sessions['one']!.attempts.single.text, 'nil means no error');
  });

  for (final (spent, expected) in [
    (true, en.checkFailedCounted(en.errorBusy)),
    (false, en.checkFailedNotCounted(en.errorBusy)),
    (null, en.errorBusy),
  ]) {
    testWidgets('a failed check says whether it was counted ($spent)', (
      tester,
    ) async {
      tall(tester);
      final checker = Checker()
        ..failure = AssessmentFailure('provider_busy', spent: spent);
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: base(),
            store: MemoryStore(),
            assessmentService: checker,
          ),
        ),
      );
      await answerAndCheck(tester, 'nil means no error');
      expect(find.text(expected), findsOneWidget);
      if (spent == null) {
        expect(find.textContaining('This check was'), findsNothing);
      }
    });
  }

  testWidgets('checks left show near both check buttons while current', (
    tester,
  ) async {
    tall(tester);
    addTearDown(() => checkQuota.value = null);
    final now = DateTime.now().toUtc();
    checkQuota.value = CheckQuota(
      left: 3,
      resetsAt: now.add(const Duration(hours: 1)),
      observedAt: now,
    );
    final store = MemoryStore();
    await tester.pumpWidget(
      app(SessionScreen(initialSession: base(), store: store)),
    );
    await tester.pumpAndSettle();
    expect(find.text(en.checksLeft(3)), findsOneWidget);
    expect(find.text('About 3 checks left today'), findsOneWidget);
    checkQuota.value = CheckQuota(
      left: 1,
      resetsAt: now.add(const Duration(hours: 1)),
      observedAt: now,
    );
    await tester.pump();
    expect(find.text('About 1 check left today'), findsOneWidget);
    checkQuota.value = CheckQuota(
      left: 4,
      resetsAt: now.subtract(const Duration(minutes: 1)),
      observedAt: now.subtract(const Duration(hours: 2)),
    );
    await tester.pump();
    expect(find.byKey(const Key('checks-left')), findsNothing);
    checkQuota.value = CheckQuota(
      left: 0,
      resetsAt: now.add(const Duration(hours: 1)),
      observedAt: now,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      app(SessionScreen(initialSession: savedSession(), store: store)),
    );
    await tester.pumpAndSettle();
    expect(find.text(en.sessionCheckWithAi), findsOneWidget);
    expect(find.text('No checks left today'), findsOneWidget);
  });

  testWidgets(
    'the learner compares with the source: marks, note, edit, discard and clear',
    (tester) async {
      tall(tester);
      final store = MemoryStore()..sessions['one'] = savedSession();
      await open(
        tester,
        SessionScreen(initialSession: store.sessions['one']!, store: store),
      );
      await tester.tap(find.byKey(const Key('compare-source')));
      await tester.pumpAndSettle();
      expect(find.byType(SelfCheckScreen), findsOneWidget);
      expect(find.byType(KindMark), findsNothing);
      expect(find.byType(KindLabel), findsNothing);
      expect(find.text('nil means nothing failed'), findsOneWidget);
      expect(find.text(first), findsOneWidget);
      expect(find.text(second), findsOneWidget);
      FilledButton save() => tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(const Key('self-check-save')),
          matching: find.byType(FilledButton),
        ),
      );
      expect(save().onPressed, isNull);
      await markPassage(tester, 0, en.selfCheckCovered);
      await markPassage(tester, 1, en.selfCheckMissed);
      expect(
        find.descendant(
          of: find.byKey(const Key('passage-0')),
          matching: find.byType(LearnerChip),
        ),
        findsOneWidget,
      );
      expect(find.text(en.selfCheckMissedWord), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('self-check-note')),
        'I skipped the caller part.',
      );
      await tester.pump();
      expect(save().onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('self-check-save')));
      await tester.pumpAndSettle();
      expect(find.byType(SelfCheckScreen), findsNothing);
      var check = store.sessions['one']!.attempts.last.selfCheck!;
      expect(check.marks.map((mark) => (mark.quote, mark.mark)), [
        (first, SelfMark.covered),
        (second, SelfMark.missed),
      ]);
      expect(check.note, 'I skipped the caller part.');
      expect(store.sessions['one']!.stage, SessionStage.saved);
      expect(find.text(en.sessionYourComparison), findsOneWidget);
      expect(find.text(en.sessionCoveredCount(1)), findsOneWidget);
      expect(find.text(en.sessionMissedCount(1)), findsOneWidget);
      expect(find.text('I skipped the caller part.'), findsOneWidget);

      await tester.tap(find.text(en.sessionEditComparison));
      await tester.pumpAndSettle();
      expect(find.text(en.selfCheckCovered), findsOneWidget);
      expect(find.text(en.selfCheckMissedWord), findsOneWidget);
      await markPassage(tester, 1, en.selfCheckDifferent);
      expect(find.text(en.selfCheckDifferentWord), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(en.selfCheckDiscardTitle), findsOneWidget);
      await tester.tap(find.text(en.selfCheckKeepEditing));
      await tester.pumpAndSettle();
      expect(find.byType(SelfCheckScreen), findsOneWidget);
      expect(find.text(en.selfCheckDifferentWord), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.selfCheckDiscard));
      await tester.pumpAndSettle();
      expect(find.byType(SelfCheckScreen), findsNothing);
      check = store.sessions['one']!.attempts.last.selfCheck!;
      expect(check.marks.last.mark, SelfMark.missed);

      await tester.tap(find.text(en.sessionEditComparison));
      await tester.pumpAndSettle();
      await markPassage(tester, 0, en.selfCheckClear);
      await tester.tap(find.byKey(const Key('self-check-save')));
      await tester.pumpAndSettle();
      check = store.sessions['one']!.attempts.last.selfCheck!;
      expect(check.marks.map((mark) => (mark.quote, mark.mark)), [
        (second, SelfMark.missed),
      ]);
      expect(find.text(en.sessionCoveredCount(1)), findsNothing);
      expect(find.text(en.sessionMissedCount(1)), findsOneWidget);

      await tester.tap(find.text(en.sessionEditComparison));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(en.selfCheckDiscardTitle), findsNothing);
      expect(find.byType(SelfCheckScreen), findsNothing);
    },
  );

  testWidgets('a partial quote from an earlier comparison stays on edit', (
    tester,
  ) async {
    tall(tester);
    final now = DateTime.now().toUtc();
    final session = savedSession().recordSelfCheck(
      SelfCheck(
        marks: const [
          SelfCheckMark(
            quote: 'the caller decides what to do next',
            mark: SelfMark.missed,
          ),
        ],
        at: now,
      ),
      now,
    );
    final store = MemoryStore()..sessions['one'] = session;
    await open(tester, SessionScreen(initialSession: session, store: store));
    await tester.tap(find.text(en.sessionEditComparison));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('passage-1')),
        matching: find.text(en.selfCheckMissedWord),
      ),
      findsOneWidget,
    );
    await markPassage(tester, 0, en.selfCheckCovered);
    await tester.tap(find.byKey(const Key('self-check-save')));
    await tester.pumpAndSettle();
    expect(
      store.sessions['one']!.attempts.last.selfCheck!.marks.map(
        (mark) => mark.quote,
      ),
      [first, 'the caller decides what to do next'],
    );
  });

  testWidgets('AI feedback also offers the learner comparison', (tester) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = checkedSession();
    await open(
      tester,
      SessionScreen(initialSession: store.sessions['one']!, store: store),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('compare-source')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('compare-source')));
    await tester.pumpAndSettle();
    await markPassage(tester, 1, en.selfCheckDifferent);
    await tester.tap(find.byKey(const Key('self-check-save')));
    await tester.pumpAndSettle();
    final session = store.sessions['one']!;
    expect(session.stage, SessionStage.feedback);
    expect(session.attempts.single.checkedByAi, isTrue);
    expect(session.attempts.single.selfCheck!.marks.single.quote, second);
    await tester.scrollUntilVisible(
      find.text(en.sessionDifferentCount(1)),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(en.sessionDifferentCount(1)), findsOneWidget);
  });

  testWidgets('screen readers hear each passage as a button with its mark', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tall(tester);
    await tester.pumpWidget(
      app(
        SelfCheckScreen(
          source: source,
          answer: 'nil means nothing failed',
          onSave: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byKey(const Key('passage-0'))),
      isSemantics(
        label: first,
        hint: en.selfCheckPassageHint,
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await markPassage(tester, 0, en.selfCheckCovered);
    expect(
      tester.getSemantics(find.byKey(const Key('passage-0'))),
      isSemantics(
        label: en.selfCheckPassageMarked(first, en.selfCheckCovered),
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a failed comparison save keeps the marks on screen', (
    tester,
  ) async {
    tall(tester);
    var attempts = 0;
    await tester.pumpWidget(
      app(
        Host(
          SelfCheckScreen(
            source: source,
            answer: 'x',
            onSave: (_) async => ++attempts > 1,
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await markPassage(tester, 0, en.selfCheckCovered);
    await tester.tap(find.byKey(const Key('self-check-save')));
    await tester.pumpAndSettle();
    expect(find.text(en.selfCheckSaveFailed), findsOneWidget);
    expect(find.text(en.selfCheckCovered), findsOneWidget);
    await tester.tap(find.byKey(const Key('self-check-save')));
    await tester.pumpAndSettle();
    expect(find.byType(SelfCheckScreen), findsNothing);
    expect(attempts, 2);
  });

  testWidgets('Finish for now keeps the stage and draft, then leaves', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = base();
    await open(tester, SessionScreen(initialSession: base(), store: store));
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'Half an idea',
    );
    await tester.pump();
    await tester.tap(find.byTooltip(en.sessionMore));
    await tester.pumpAndSettle();
    expect(find.text(en.sessionRevisitLater), findsNothing);
    expect(find.text(en.sessionStopRevisiting), findsNothing);
    expect(find.text(en.sessionDelete), findsOneWidget);
    await tester.tap(find.text(en.designFeedbackFinish));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    var session = store.sessions['one']!;
    expect(session.isFinished, isTrue);
    expect(session.stage, SessionStage.explaining);
    expect(session.draft, 'Half an idea');

    await tester.pumpWidget(
      app(SessionScreen(initialSession: session, store: store)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Half an idea'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'Half an idea, now more',
    );
    await tester.pump(const Duration(milliseconds: 400));
    session = store.sessions['one']!;
    expect(session.isActive, isTrue);
    expect(session.draft, 'Half an idea, now more');
  });

  testWidgets('the result Finish button finishes; plain Back does not', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = savedSession();
    await open(
      tester,
      SessionScreen(initialSession: store.sessions['one']!, store: store),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(store.sessions['one']!.isActive, isTrue);
    expect(store.sessions['one']!.stage, SessionStage.saved);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finish-for-now')));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(store.sessions['one']!.isFinished, isTrue);
    expect(store.sessions['one']!.stage, SessionStage.saved);
  });

  testWidgets('Revisit later plans local midnight of the chosen day', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = savedSession();
    await open(
      tester,
      SessionScreen(initialSession: store.sessions['one']!, store: store),
    );
    await menu(tester, en.sessionRevisitLater);
    expect(find.text(en.revisitSheetTitle), findsOneWidget);
    expect(find.text(en.revisitInTwoDays), findsOneWidget);
    await tester.tap(inSheet(en.revisitTomorrow));
    await tester.pumpAndSettle();
    var session = store.sessions['one']!;
    expect(session.stage, SessionStage.reviewDue);
    expect(session.reviewPlanned, isTrue);
    expect(session.reviewAt, localDay(1).toUtc());
    expect(find.text(en.reviewWaitHeadline), findsOneWidget);
    final date = const DefaultMaterialLocalizations().formatShortMonthDay(
      localDay(1),
    );
    expect(find.text(en.reviewWaitNotice(date)), findsOneWidget);

    await menu(tester, en.sessionRevisitLater);
    await tester.tap(inSheet(en.revisitInAWeek));
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.reviewAt, localDay(7).toUtc());

    final target = localDay(10);
    await tester.tap(find.byKey(const Key('change-date')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(en.revisitPickDate));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        const DefaultMaterialLocalizations().inputDateModeButtonLabel,
      ),
    );
    await tester.pumpAndSettle();
    String two(int value) => value.toString().padLeft(2, '0');
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      '${two(target.month)}/${two(target.day)}/${target.year}',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    session = store.sessions['one']!;
    expect(session.reviewAt, target.toUtc());
    expect(session.attempts, hasLength(1));
  });

  testWidgets('Change date keeps the started review answer', (tester) async {
    tall(tester);
    final session = plannedReview(draft: 'From memory so far');
    final store = MemoryStore()..sessions['one'] = session;
    await open(tester, SessionScreen(initialSession: session, store: store));
    expect(find.text(en.reviewWaitHeadline), findsOneWidget);
    await tester.tap(find.byKey(const Key('change-date')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(en.revisitInTwoDays));
    await tester.pumpAndSettle();
    final changed = store.sessions['one']!;
    expect(changed.reviewAt, localDay(2).toUtc());
    expect(changed.draft, 'From memory so far');
    expect(changed.stage, SessionStage.reviewDue);
  });

  testWidgets('Stop revisiting asks first, then ends the path calmly', (
    tester,
  ) async {
    tall(tester);
    final session = plannedReview(draft: 'Started');
    final store = MemoryStore()..sessions['one'] = session;
    await open(tester, SessionScreen(initialSession: session, store: store));
    await tester.tap(find.byKey(const Key('stop-revisiting')));
    await tester.pumpAndSettle();
    expect(find.text(en.stopRevisitingTitle), findsOneWidget);
    expect(find.text(en.stopRevisitingDraft), findsOneWidget);
    await tester.tap(inDialog(en.cancel));
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.stage, SessionStage.reviewDue);
    await tester.tap(find.byKey(const Key('stop-revisiting')));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(en.sessionStopRevisiting));
    await tester.pumpAndSettle();
    final stopped = store.sessions['one']!;
    expect(stopped.stage, SessionStage.complete);
    expect(stopped.isFinished, isTrue);
    expect(stopped.reviewAt, isNull);
    expect(stopped.draft, isEmpty);
    expect(find.text(en.stageComplete), findsOneWidget);
  });

  testWidgets('a due review offers Stop revisiting in the menu', (
    tester,
  ) async {
    tall(tester);
    final now = DateTime.now().toUtc();
    final session = savedSession().requestReview(
      now.subtract(const Duration(minutes: 1)),
      now,
    );
    expect(session.reviewIsDue, isTrue);
    final store = MemoryStore()..sessions['one'] = session;
    await open(tester, SessionScreen(initialSession: session, store: store));
    expect(find.byKey(const Key('answer-field')), findsOneWidget);
    await menu(tester, en.sessionStopRevisiting);
    expect(find.text(en.stopRevisitingDraft), findsNothing);
    await tester.tap(inDialog(en.sessionStopRevisiting));
    await tester.pumpAndSettle();
    expect(store.sessions['one']!.stage, SessionStage.complete);
  });

  testWidgets('Done for now summarises the path without pressure', (
    tester,
  ) async {
    tall(tester);
    final now = DateTime.now().toUtc();
    final session = savedSession()
        .recordSelfCheck(
          SelfCheck(
            marks: const [SelfCheckMark(quote: first, mark: SelfMark.covered)],
            at: now,
          ),
          now,
        )
        .continueAfterFeedback(now)
        .saveDraft('Revised words', now)
        .submitPractice(now);
    final revised = session
        .attachFeedback(feedbackFor('Revised words'), 'Revised words', now)
        .continueAfterFeedback(now)
        .saveDraft('A new example', now)
        .saveWithoutCheck(now);
    expect(revised.nextStage, SessionStage.complete);
    final store = MemoryStore()..sessions['one'] = revised;
    await open(tester, SessionScreen(initialSession: revised, store: store));
    await tester.tap(find.text(en.sessionWrapUp));
    await tester.pumpAndSettle();
    final done = store.sessions['one']!;
    expect(done.stage, SessionStage.complete);
    expect(done.isFinished, isTrue);
    expect(done.reviewAt, isNull);
    expect(find.text(en.stageComplete), findsOneWidget);
    expect(find.text(en.completeAnswers(3)), findsOneWidget);
    expect(find.text(en.completeChecked(1)), findsOneWidget);
    expect(find.text(en.completeSaved(2)), findsOneWidget);
    expect(find.text(en.completeCompared(1)), findsOneWidget);
    expect(find.text(en.completeBody), findsOneWidget);
    expect(find.textContaining('!'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(LButton),
        matching: find.text(en.sessionRevisitLater),
      ),
      findsOneWidget,
    );
    expect(find.byType(XLButton), findsNothing);
    await tester.tap(find.text(en.backToToday));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(store.sessions['one']!.stage, SessionStage.complete);
  });

  testWidgets('deleting asks first and a fresh draft never brings it back', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = base();
    await open(tester, SessionScreen(initialSession: base(), store: store));
    await tester.enterText(find.byKey(const Key('answer-field')), 'Typed');
    await tester.pump();
    await menu(tester, en.sessionDelete);
    expect(find.text(en.deleteSessionTitle), findsOneWidget);
    expect(find.text(en.deleteSessionBody), findsOneWidget);
    await tester.tap(inDialog(en.cancel));
    await tester.pumpAndSettle();
    expect(store.sessions, contains('one'));
    expect(find.byType(SessionScreen), findsOneWidget);

    final gate = Completer<void>();
    store.writeGate = gate;
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'Typed just before deleting',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await menu(tester, en.sessionDelete);
    await tester.tap(inDialog(en.deleteAction));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    gate.complete();
    store.writeGate = null;
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    expect(find.byType(SessionScreen), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
  });

  testWidgets('deleting everything from Settings closes the open session', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()
      ..sessions['one'] = base()
      ..strictUpdates = true;
    final checker = Checker()..failure = const AssessmentFailure('unavailable');
    await open(
      tester,
      SessionScreen(
        initialSession: base(),
        store: store,
        assessmentService: checker,
      ),
    );
    await answerAndCheck(tester, 'nil means no error');
    await tester.scrollUntilVisible(
      find.text(en.connectionSettings),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(en.connectionSettings));
    await tester.pumpAndSettle();
    await openSection(tester, 'backup');
    await tester.scrollUntilVisible(
      find.text(en.settingsDeleteAll),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(en.settingsDeleteAll));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(en.settingsDeleteEverything));
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(en.libraryDeleted), findsOneWidget);
    expect(store.sessions, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
  });

  testWidgets('a session deleted elsewhere is never written back', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()
      ..sessions['one'] = base()
      ..strictUpdates = true;
    await open(tester, SessionScreen(initialSession: base(), store: store));
    store.sessions.remove('one');
    await tester.enterText(find.byKey(const Key('answer-field')), 'Typed');
    await tester.pump(const Duration(milliseconds: 400));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(store.sessions, isEmpty);
  });

  testWidgets('a lifecycle flush during the leave animation cannot restore', (
    tester,
  ) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = base();
    await open(tester, SessionScreen(initialSession: base(), store: store));
    await tester.enterText(find.byKey(const Key('answer-field')), 'Typed');
    await tester.pump();
    await menu(tester, en.sessionDelete);
    await tester.tap(inDialog(en.deleteAction));
    await tester.pump();
    await tester.pump();
    expect(store.sessions, isEmpty);
    expect(find.byType(SessionScreen), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('a failed delete keeps the session and says so', (tester) async {
    tall(tester);
    final store = MemoryStore()..sessions['one'] = savedSession();
    await open(
      tester,
      SessionScreen(initialSession: store.sessions['one']!, store: store),
    );
    store.failWrites = true;
    await menu(tester, en.sessionDelete);
    await tester.tap(inDialog(en.deleteAction));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(store.sessions, contains('one'));
    await tester.scrollUntilVisible(
      find.text(en.deleteSessionFailed),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(en.deleteSessionFailed), findsOneWidget);
    store.failWrites = false;
    await menu(tester, en.sessionDelete);
    await tester.tap(inDialog(en.deleteAction));
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    expect(find.byType(SessionScreen), findsNothing);
  });

  testWidgets('the menu offers what the stage allows', (tester) async {
    tall(tester);
    final store = MemoryStore();
    for (final (session, revisit, stop) in [
      (savedSession(), true, false),
      (checkedSession(), true, false),
      (plannedReview(), true, true),
    ]) {
      store.sessions['one'] = session;
      await tester.pumpWidget(
        app(SessionScreen(initialSession: session, store: store)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.sessionMore));
      await tester.pumpAndSettle();
      final menuFinish = find.ancestor(
        of: find.text(en.designFeedbackFinish),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
      );
      expect(menuFinish, stop ? findsNothing : findsOneWidget);
      expect(find.text(en.sessionDelete), findsOneWidget);
      expect(
        find.text(en.sessionRevisitLater),
        revisit ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(en.sessionStopRevisiting),
        stop ? findsWidgets : findsNothing,
      );
      await tester.tapAt(const Offset(10, 2000));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('saved and comparison views fit 320 dp with 2.0x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now().toUtc();
    final session =
        savedSession(
          'A nil error means the call worked, and a non-nil error tells the caller what failed.',
        ).recordSelfCheck(
          SelfCheck(
            marks: const [
              SelfCheckMark(quote: first, mark: SelfMark.covered),
              SelfCheckMark(quote: second, mark: SelfMark.different),
            ],
            note: 'I put the caller part in my own words.',
            at: now,
          ),
          now,
        );
    final store = MemoryStore()..sessions['one'] = session;
    await tester.pumpWidget(
      app(SessionScreen(initialSession: session, store: store), scale: 2.0),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('compare-source')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('compare-source')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('passage-0')),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('passage-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('passage-0')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(inSheet(en.selfCheckClear), findsOneWidget);
  });

  testWidgets('the comparison screen reads right to left in Arabic', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const arabic =
        'الخطأ الفارغ يعني أنه لا يوجد خطأ. المستدعي يقرر ما يفعله بعد ذلك؟';
    final ar = lookupAppLocalizations(const Locale('ar'));
    await tester.pumpWidget(
      app(
        SelfCheckScreen(
          source: arabic,
          answer: 'لا يوجد خطأ',
          onSave: (_) async => true,
        ),
        language: 'ar',
        scale: 1.3,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      Directionality.of(tester.element(find.byKey(const Key('passage-0')))),
      TextDirection.rtl,
    );
    expect(find.byKey(const Key('passage-1')), findsOneWidget);
    expect(find.byKey(const Key('passage-2')), findsNothing);
    await tester.tap(find.byKey(const Key('passage-1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(inSheet(ar.selfCheckDifferent));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('passage-1')),
        matching: find.byType(LearnerChip),
      ),
      findsOneWidget,
    );
    final chip = tester.getRect(find.byType(LearnerChip));
    final icon = tester.getRect(
      find.descendant(
        of: find.byType(LearnerChip),
        matching: find.byIcon(Icons.edit_note),
      ),
    );
    expect(icon.center.dx, greaterThan(chip.center.dx));
    expect(tester.takeException(), isNull);
  });
}
