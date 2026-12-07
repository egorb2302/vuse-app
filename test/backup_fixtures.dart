import 'package:vuse/domain/learning_session.dart';

const fixtureSource =
    'A nil error means no error was returned. A non-nil error describes the failure, and the caller decides what to do next.';

final fixtureStart = DateTime.utc(2026, 11, 1, 9, 30, 15, 123, 456);

Map<String, dynamic> fixtureFeedback(
  String answer, {
  String question = 'What does a non-nil error tell you?',
}) => {
  'summary': 'Test fixture feedback, not a live check.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': answer,
      'explanation': 'The passage states this directly.',
      'evidenceQuote': 'A nil error means no error was returned.',
    },
    {
      'kind': 'unverified',
      'answerQuote': answer,
      'explanation': 'The passage does not cover every detail here.',
      'evidenceQuote': '',
    },
  ],
  'followUp': {
    'question': question,
    'purpose': 'Connect the error value to the next step.',
  },
};

LearningSession fixtureBase(String id, {String title = 'Go errors'}) =>
    LearningSession(
      id: id,
      title: title,
      goal: 'Explain what a nil error tells you.',
      source: fixtureSource,
      sourceLabel: 'vuse test passage',
      sourceUrl: 'https://go.dev/ref/spec',
      transferQuestion: 'What changes when the error is not nil?',
      createdAt: fixtureStart,
      updatedAt: fixtureStart,
    );

DateTime fixtureAt(int minutes) =>
    fixtureStart.add(Duration(minutes: minutes, microseconds: minutes * 7));

LearningSession _checked(LearningSession session, int minute) {
  final answer = session.attempts.last.text;
  return session.attachFeedback(
    fixtureFeedback(answer),
    answer,
    fixtureAt(minute),
  );
}

LearningSession fixtureExplaining() => fixtureBase(
  '1762000000000001',
  title: 'Draft with help',
).saveDraft('A nil error means nothing failed', fixtureAt(1), helpUsed: true);

LearningSession fixturePending() =>
    fixtureBase('1762000000000002', title: 'Pending explanation')
        .saveDraft('nil means no error was returned', fixtureAt(2))
        .submitExplanation(fixtureAt(3));

LearningSession fixtureChecked() => _checked(
  fixtureBase('1762000000000003', title: 'Checked explanation')
      .saveDraft('A nil error means no error', fixtureAt(4), helpUsed: true)
      .submitExplanation(fixtureAt(5)),
  6,
);

LearningSession fixturePendingFollowUp() =>
    _checked(
          fixtureBase('1762000000000004', title: 'Pending follow-up')
              .saveDraft('nil means success', fixtureAt(7))
              .submitExplanation(fixtureAt(8)),
          9,
        )
        .continueAfterFeedback(fixtureAt(10))
        .saveDraft(
          'A non-nil error describes the failure',
          fixtureAt(11),
          helpUsed: true,
        )
        .submitPractice(fixtureAt(12));

LearningSession fixtureReview() {
  var session = _checked(
    fixtureBase('1762000000000005', title: 'Delayed review')
        .saveDraft('nil means no error', fixtureAt(13))
        .submitExplanation(fixtureAt(14)),
    15,
  ).continueAfterFeedback(fixtureAt(16));
  var minute = 17;
  for (final answer in [
    'A non-nil error describes the failure',
    'nil means the call returned no error',
    'A failed open returns a non-nil error',
  ]) {
    session = _checked(
      session
          .saveDraft(answer, fixtureAt(minute))
          .submitPractice(fixtureAt(minute + 1)),
      minute + 2,
    ).continueAfterFeedback(fixtureAt(minute + 3));
    minute += 4;
  }
  return session.requestReview(
    fixtureAt(minute).add(const Duration(days: 2)),
    fixtureAt(minute),
  );
}

LearningSession fixtureSelfChecked() =>
    fixtureBase('1762000000000006', title: 'Saved and compared')
        .saveDraft('nil means nothing went wrong', fixtureAt(40))
        .saveWithoutCheck(fixtureAt(41))
        .recordSelfCheck(
          SelfCheck(
            marks: const [
              SelfCheckMark(
                quote: 'A nil error means no error was returned.',
                mark: SelfMark.covered,
              ),
              SelfCheckMark(
                quote: 'the caller decides what to do next',
                mark: SelfMark.missed,
              ),
            ],
            note: 'I skipped the caller part.',
            at: fixtureAt(42),
          ),
          fixtureAt(42),
        )
        .continueAfterFeedback(fixtureAt(43))
        .saveDraft('The caller decides what happens next', fixtureAt(44))
        .finish(fixtureAt(45));

LearningSession fixtureDisputedAgain() {
  final checked = _checked(
    fixtureBase('1762000000000007', title: 'Explained twice')
        .saveDraft('nil means no error', fixtureAt(50))
        .submitExplanation(fixtureAt(51)),
    52,
  ).setDispute(1, DisputeMark.unclear, fixtureAt(53));
  return checked
      .chooseNext(SessionStage.explaining, fixtureAt(54))
      .saveDraft('A nil error says the call worked', fixtureAt(55))
      .saveWithoutCheck(fixtureAt(56))
      .setPinned(true, fixtureAt(57));
}

LearningSession fixtureArchived() =>
    fixtureChecked().chooseNext(SessionStage.complete, fixtureAt(60));

List<LearningSession> representativeSessions() => [
  fixtureExplaining(),
  fixturePending(),
  fixtureChecked(),
  fixturePendingFollowUp(),
  fixtureReview(),
];

List<LearningSession> ownPaceSessions() => [
  fixtureSelfChecked(),
  fixtureDisputedAgain(),
  LearningSession.fromJson({
    ...fixtureArchived().archive(fixtureAt(61)).toJson(),
    'id': '1762000000000008',
  }),
];
