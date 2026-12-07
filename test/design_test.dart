import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/design.dart';
import 'package:vuse/ui/l10n.dart';

void main() {
  final now = DateTime.utc(2026, 11, 6, 9);
  LearningSession start([String id = 'session-1']) => LearningSession(
    id: id,
    title: 'The JavaScript event loop',
    goal: 'Explain the order of callbacks',
    source: 'Promise callbacks run before timers.',
    transferQuestion: 'Give a new example',
    createdAt: now,
    updatedAt: now,
  );
  const feedback = {
    'summary': 'ok',
    'findings': [],
    'followUp': {'question': 'Which runs first?', 'purpose': 'order'},
  };
  LearningSession answer(LearningSession session, String text) {
    final pending = session.stage == SessionStage.explaining
        ? session.saveDraft(text, now).submitExplanation(now)
        : session.saveDraft(text, now).submitPractice(now);
    return pending;
  }

  LearningSession check(LearningSession session) =>
      session.attachFeedback(feedback, session.attempts.last.text, now);

  test('assessment kinds map to the three design kinds and labels', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(findingKindFor('correct'), FindingKind.matches);
    expect(findingKindFor('revise'), FindingKind.revisit);
    expect(findingKindFor('unverified'), FindingKind.unverified);
    expect(findingKindFor('anything else'), FindingKind.unverified);
    expect(findingKindFor(null), FindingKind.unverified);
    expect(findingKindLabel(l10n, FindingKind.matches), 'Matches your source');
    expect(findingKindLabel(l10n, FindingKind.revisit), 'Worth another look');
    expect(
      findingKindLabel(l10n, FindingKind.unverified),
      'Not verified by this source',
    );
    expect(loopStepLabels(l10n), [
      'Read',
      'Explain',
      'Check',
      'Question',
      'Revise',
      'Apply',
      'Revisit',
    ]);
  });

  test('the loop step and progress follow the session through the loop', () {
    final seen = <(SessionStage, int, double)>[];
    void record(LearningSession session) => seen.add((
      session.stage,
      loopStepFor(session),
      loopProgressFor(session),
    ));
    var session = start();
    record(session);
    record(session.saveDraft('Timers wait', now));
    for (final text in ['first', 'second', 'third', 'fourth']) {
      session = answer(session, text);
      record(session);
      session = check(session);
      record(session);
      session = session.continueAfterFeedback(now);
      record(session);
    }
    expect(seen, [
      (SessionStage.explaining, 0, 0 / 7),
      (SessionStage.explaining, 1, 1 / 7),
      (SessionStage.awaitingFeedback, 2, 2 / 7),
      (SessionStage.feedback, 2, 3 / 7),
      (SessionStage.followUp, 3, 3 / 7),
      (SessionStage.awaitingFeedback, 3, 3 / 7),
      (SessionStage.feedback, 3, 4 / 7),
      (SessionStage.revision, 4, 4 / 7),
      (SessionStage.awaitingFeedback, 4, 4 / 7),
      (SessionStage.feedback, 4, 5 / 7),
      (SessionStage.transfer, 5, 5 / 7),
      (SessionStage.awaitingFeedback, 5, 5 / 7),
      (SessionStage.feedback, 5, 6 / 7),
      (SessionStage.complete, 6, 6 / 7),
    ]);
  });

  test('saved answers read like feedback and reviews sit at the last step', () {
    final saved = start().saveDraft('Timers wait', now).saveWithoutCheck(now);
    expect(saved.stage, SessionStage.saved);
    expect(loopStepFor(saved), 2);
    expect(loopProgressFor(saved), 3 / 7);
    var session = start();
    for (final text in ['first', 'second', 'third', 'fourth']) {
      session = check(answer(session, text)).continueAfterFeedback(now);
    }
    final review = session.requestReview(now.add(const Duration(days: 2)), now);
    expect(review.stage, SessionStage.reviewDue);
    expect(loopStepFor(review), 6);
    expect(loopProgressFor(review), 6 / 7);
    final due = session.requestReview(
      now.subtract(const Duration(days: 1)),
      now,
    );
    final resultOfReview = check(answer(due, 'later'));
    expect(loopStepFor(resultOfReview), 6);
    expect(loopProgressFor(resultOfReview), 7 / 7);
    final early = check(answer(start(), 'only one'))
        .requestReview(now.add(const Duration(days: 2)), now);
    expect(loopStepFor(early), 6);
    expect(
      loopProgressFor(early),
      3 / 7,
      reason: 'progress counts what was done',
    );
    final again = session.chooseNext(SessionStage.explaining, now);
    expect(loopStepFor(again), 1);
    expect(
      loopProgressFor(again),
      6 / 7,
      reason: 'explaining again keeps progress',
    );
  });

  test('a material keeps its glyph shape and materials vary', () {
    expect(materialShapeFor(start('a-1')), materialShapeFor(start('a-1')));
    final shapes = {for (var i = 0; i < 40; i++) materialShapeFor(start('$i'))};
    expect(shapes.length, greaterThan(2));
  });

  test('a sentence splits around its variable part', () {
    expect(sentenceParts('You explained the event loop.', 'the event loop'), [
      'You explained ',
      'the event loop',
      '.',
    ]);
    expect(sentenceParts('No match here', 'loop'), ['No match here']);
  });

  for (final code in ['en', 'ar']) {
    testWidgets('$code marked text starts at the reading edge', (tester) async {
      final answer = code == 'ar' ? 'الماء يغلي' : 'Water boils';
      await tester.pumpWidget(
        VuseApp(
          language: ValueNotifier(Locale(code)),
          theme: vuseTheme(Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: MarkedText(
                  text: answer,
                  marks: [
                    InkMark(
                      start: 0,
                      end: answer.length,
                      color: VuseColors.matches,
                      style: InkMarkStyle.underline,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final paint = find.descendant(
        of: find.byType(MarkedText),
        matching: find.byType(CustomPaint),
      );
      final box = tester.renderObject<RenderBox>(paint);
      expect(box.size.width, 300);
      final canvas = TestRecordingCanvas();
      tester.widget<CustomPaint>(paint).painter!.paint(canvas, box.size);
      final xs = [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawLine)
            for (final point in call.invocation.positionalArguments.take(2))
              (point as Offset).dx,
      ];
      expect(xs, isNotEmpty);
      final left = xs.reduce((a, b) => a < b ? a : b);
      final right = xs.reduce((a, b) => a > b ? a : b);
      expect(right - left, lessThan(240));
      if (code == 'ar') {
        expect(right, closeTo(300, 1));
      } else {
        expect(left, closeTo(0, 1));
      }
    });

    testWidgets('$code renders the design system on a small screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var added = 0;
      var answered = 0;
      const answerText =
          'JavaScript runs everything on one thread. A setTimeout with 0 ms '
          'runs first, before promises.';
      const claim = 'A setTimeout with 0 ms runs first, before promises.';
      final claimAt = answerText.indexOf(claim);
      await tester.pumpWidget(
        VuseApp(
          language: ValueNotifier(Locale(code)),
          theme: vuseTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            floatingActionButton: LargeExtendedFab(
              label: 'Add material',
              onPressed: () => added++,
            ),
            floatingActionButtonLocation: const InsetEndFloatFabLocation(),
            bottomNavigationBar: VuseNavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
            ),
            body: ListView(
              padding: const EdgeInsets.all(VuseSpace.containerMargin),
              children: [
                const SectionLabel('Your materials'),
                Container(
                  color: VuseColors.lit,
                  child: LoopTrace(
                    current: 3,
                    color: VuseColors.onLit,
                    background: VuseColors.lit,
                    nowDetail: 'about 2 min',
                    endLabel: 'Revisit in 3 days',
                  ),
                ),
                Row(
                  children: [
                    for (final shape in GlyphShape.values)
                      MaterialGlyph(shape: shape, progress: 3 / 7, size: 32),
                  ],
                ),
                for (final kind in FindingKind.values) KindLabel(kind),
                const DistributionBar(
                  counts: {
                    FindingKind.matches: 2,
                    FindingKind.revisit: 1,
                    FindingKind.unverified: 1,
                  },
                ),
                MarkedText(
                  text: answerText,
                  marks: [
                    InkMark(
                      start: 0,
                      end: 41,
                      color: VuseColors.matches,
                      style: InkMarkStyle.underline,
                    ),
                    InkMark(
                      start: claimAt,
                      end: claimAt + claim.length,
                      color: VuseColors.revisit.withValues(alpha: 0.2),
                      style: InkMarkStyle.band,
                    ),
                  ],
                  markers: const [
                    InlineKindMarker(
                      offset: 41,
                      kind: FindingKind.matches,
                      number: 1,
                    ),
                    InlineKindMarker(
                      offset: answerText.length,
                      kind: FindingKind.revisit,
                      number: 2,
                    ),
                  ],
                ),
                const ContentSentence([
                  'Three days ago you explained ',
                  'compound interest',
                  '.',
                ]),
                ProvenanceRow(
                  label: const TextSpan(text: 'Checked against your source'),
                  detail: '5 passages',
                  onTap: () {},
                ),
                LButton(
                  label: 'Continue',
                  tone: ButtonTone.onLit,
                  onPressed: () {},
                ),
                XLButton(
                  label: 'Check against my source',
                  onPressed: () => answered++,
                ),
                const SizedBox(height: 240),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Add material'));
      expect(added, 1);
      await tester.scrollUntilVisible(
        find.text('Check against my source'),
        200,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check against my source'));
      expect(answered, 1);
      expect(added, 1);
      final l10n = lookupAppLocalizations(Locale(code));
      expect(find.text(l10n.designNavLibrary), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
