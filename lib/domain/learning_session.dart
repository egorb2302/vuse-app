enum AttemptKind { explanation, followUp, revision, transfer, delayedReview }

enum SessionStage {
  explaining,
  awaitingFeedback,
  feedback,
  saved,
  followUp,
  revision,
  transfer,
  complete,
  reviewDue,
}

enum SessionStatus { active, finished, archived }

enum SelfMark { covered, missed, different }

enum DisputeMark { disagree, unclear }

const sessionSchemaVersion = 2;
const beginnerAudience = 'beginner';
const selfCheckMaxMarks = 300;
const selfCheckMaxQuote = 1500;
const selfCheckMaxNote = 1000;

const resultStages = {SessionStage.feedback, SessionStage.saved};

class SelfCheckMark {
  const SelfCheckMark({required this.quote, required this.mark});

  final String quote;
  final SelfMark mark;

  Map<String, Object?> toJson() => {'quote': quote, 'mark': mark.name};

  factory SelfCheckMark.fromJson(Map<String, dynamic> json) => SelfCheckMark(
    quote: json['quote'] as String,
    mark: SelfMark.values.byName(json['mark'] as String),
  );
}

class SelfCheck {
  SelfCheck({
    required List<SelfCheckMark> marks,
    this.note = '',
    required this.at,
  }) : marks = List.unmodifiable(marks);

  final List<SelfCheckMark> marks;
  final String note;
  final DateTime at;

  int count(SelfMark mark) => marks.where((m) => m.mark == mark).length;

  Map<String, Object?> toJson() => {
    'marks': marks.map((mark) => mark.toJson()).toList(),
    'note': note,
    'at': at.toUtc().toIso8601String(),
  };

  factory SelfCheck.fromJson(Map<String, dynamic> json) => SelfCheck(
    marks: (json['marks'] as List)
        .map(
          (item) =>
              SelfCheckMark.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(),
    note: json['note'] as String? ?? '',
    at: DateTime.parse(json['at'] as String).toUtc(),
  );
}

class FindingDispute {
  const FindingDispute({required this.finding, required this.mark});

  final int finding;
  final DisputeMark mark;

  Map<String, Object?> toJson() => {'finding': finding, 'mark': mark.name};

  factory FindingDispute.fromJson(Map<String, dynamic> json) => FindingDispute(
    finding: json['finding'] as int,
    mark: DisputeMark.values.byName(json['mark'] as String),
  );
}

class LearningAttempt {
  LearningAttempt({
    required this.kind,
    required this.text,
    required this.at,
    required this.usedHelp,
    required this.prompt,
    this.feedback,
    this.selfCheck,
    List<FindingDispute> disputes = const [],
  }) : disputes = List.unmodifiable(disputes);

  final AttemptKind kind;
  final String text;
  final DateTime at;
  final bool usedHelp;
  final String prompt;
  final Map<String, dynamic>? feedback;
  final SelfCheck? selfCheck;
  final List<FindingDispute> disputes;

  bool get checkedByAi => feedback != null;
  bool get checkedBySelf => selfCheck != null;

  DisputeMark? disputeFor(int finding) {
    for (final dispute in disputes) {
      if (dispute.finding == finding) return dispute.mark;
    }
    return null;
  }

  LearningAttempt _with({
    Map<String, dynamic>? feedback,
    SelfCheck? selfCheck,
    bool clearSelfCheck = false,
    List<FindingDispute>? disputes,
  }) => LearningAttempt(
    kind: kind,
    text: text,
    at: at,
    usedHelp: usedHelp,
    prompt: prompt,
    feedback: feedback ?? this.feedback,
    selfCheck: clearSelfCheck ? null : selfCheck ?? this.selfCheck,
    disputes: disputes ?? this.disputes,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'text': text,
    'at': at.toUtc().toIso8601String(),
    'usedHelp': usedHelp,
    'prompt': prompt,
    'feedback': feedback,
    'selfCheck': selfCheck?.toJson(),
    'disputes': disputes.map((dispute) => dispute.toJson()).toList(),
  };

  factory LearningAttempt.fromJson(Map<String, dynamic> json) =>
      LearningAttempt(
        kind: AttemptKind.values.byName(json['kind'] as String),
        text: json['text'] as String,
        at: DateTime.parse(json['at'] as String).toUtc(),
        usedHelp: json['usedHelp'] as bool,
        prompt: json['prompt'] as String? ?? '',
        feedback: json['feedback'] == null
            ? null
            : Map<String, dynamic>.from(json['feedback'] as Map),
        selfCheck: json['selfCheck'] == null
            ? null
            : SelfCheck.fromJson(
                Map<String, dynamic>.from(json['selfCheck'] as Map),
              ),
        disputes: [
          for (final item in (json['disputes'] as List?) ?? const [])
            FindingDispute.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
      );
}

class LearningSession {
  LearningSession({
    required this.id,
    required this.title,
    required this.goal,
    required this.source,
    this.sourceLabel = 'Your material',
    this.sourceUrl = '',
    required this.transferQuestion,
    required this.createdAt,
    required this.updatedAt,
    this.stage = SessionStage.explaining,
    this.draft = '',
    this.usedHelp = false,
    List<LearningAttempt> attempts = const [],
    this.reviewAt,
    Map<String, dynamic>? feedback,
    this.status = SessionStatus.active,
    this.pinned = false,
    this.audience,
    this.basedOn,
  }) : assert(audience == null || audience == beginnerAudience),
       attempts = List.unmodifiable(attempts),
       feedback = feedback == null ? null : Map.unmodifiable(feedback);

  final String id;
  final String title;
  final String goal;
  final String source;
  final String sourceLabel;
  final String sourceUrl;
  final String transferQuestion;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SessionStage stage;
  final String draft;
  final bool usedHelp;
  final List<LearningAttempt> attempts;
  final DateTime? reviewAt;
  final Map<String, dynamic>? feedback;
  final SessionStatus status;
  final bool pinned;
  final String? audience;
  final String? basedOn;

  bool get forBeginner => audience == beginnerAudience;

  bool get isFinished => status == SessionStatus.finished;
  bool get isArchived => status == SessionStatus.archived;
  bool get isActive => status == SessionStatus.active;
  bool get atResult => resultStages.contains(stage);

  bool get hasFollowUpQuestion {
    final last = attempts.lastOrNull;
    final question = (last?.feedback?['followUp'] as Map?)?['question'];
    return question is String && question.trim().isNotEmpty;
  }

  LearningSession saveDraft(
    String text,
    DateTime now, {
    bool helpUsed = false,
  }) {
    if (text.length > 6000) {
      throw ArgumentError('Answer is too long.');
    }
    final helpOnly = helpUsed && text == draft;
    return _copy(
      draft: text,
      usedHelp: usedHelp || helpUsed,
      updatedAt: helpOnly ? updatedAt : now,
    );
  }

  LearningSession submitExplanation(DateTime now) {
    if (stage != SessionStage.explaining || draft.trim().isEmpty) {
      throw StateError('Write an explanation first.');
    }
    return _copy(
      stage: SessionStage.awaitingFeedback,
      attempts: [...attempts, _attempt(AttemptKind.explanation, now, goal)],
      draft: '',
      usedHelp: false,
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  AttemptKind get answerKind => switch (stage) {
    SessionStage.explaining => AttemptKind.explanation,
    SessionStage.followUp => AttemptKind.followUp,
    SessionStage.revision => AttemptKind.revision,
    SessionStage.transfer => AttemptKind.transfer,
    SessionStage.reviewDue => AttemptKind.delayedReview,
    _ => throw StateError('This stage does not accept an answer.'),
  };

  bool get acceptsAnswer => switch (stage) {
    SessionStage.explaining ||
    SessionStage.followUp ||
    SessionStage.revision ||
    SessionStage.transfer => true,
    SessionStage.reviewDue => reviewIsDue,
    _ => false,
  };

  LearningSession saveWithoutCheck(
    DateTime now, {
    String reviewQuestion = defaultReviewQuestion,
  }) {
    if (draft.trim().isEmpty) {
      throw StateError('Write your answer first.');
    }
    if (!acceptsAnswer) {
      throw StateError('This stage does not accept an answer.');
    }
    return _copy(
      stage: SessionStage.saved,
      attempts: [
        ...attempts,
        _attempt(answerKind, now, questionFor(reviewQuestion)),
      ],
      draft: '',
      usedHelp: false,
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  LearningSession requestCheck(DateTime now) {
    if (stage != SessionStage.saved ||
        attempts.isEmpty ||
        attempts.last.feedback != null) {
      throw StateError('There is no saved answer to check.');
    }
    return _copy(
      stage: SessionStage.awaitingFeedback,
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  LearningSession attachFeedback(
    Map<String, dynamic> value,
    String assessedAnswer,
    DateTime now,
  ) {
    if (stage != SessionStage.awaitingFeedback ||
        attempts.isEmpty ||
        attempts.last.text != assessedAnswer) {
      throw StateError('Feedback does not match the pending answer.');
    }
    return _copy(
      stage: SessionStage.feedback,
      feedback: value,
      usedHelp: false,
      updatedAt: now,
      status: SessionStatus.active,
      attempts: [
        ...attempts.take(attempts.length - 1),
        attempts.last._with(feedback: value),
      ],
    );
  }

  LearningSession recordSelfCheck(SelfCheck check, DateTime now) {
    if (!atResult || attempts.isEmpty) {
      throw StateError('There is no answer to compare.');
    }
    if (check.marks.length > selfCheckMaxMarks ||
        check.note.length > selfCheckMaxNote) {
      throw ArgumentError('The comparison is too long.');
    }
    for (final mark in check.marks) {
      if (mark.quote.trim().isEmpty ||
          mark.quote.length > selfCheckMaxQuote ||
          !source.contains(mark.quote)) {
        throw ArgumentError('A marked passage is not in the source.');
      }
    }
    final empty = check.marks.isEmpty && check.note.trim().isEmpty;
    return _copy(
      updatedAt: now,
      attempts: [
        ...attempts.take(attempts.length - 1),
        attempts.last._with(selfCheck: check, clearSelfCheck: empty),
      ],
    );
  }

  LearningSession setDispute(int finding, DisputeMark? mark, DateTime now) {
    final last = attempts.lastOrNull;
    final findings = last?.feedback?['findings'];
    if (last == null ||
        findings is! List ||
        finding < 0 ||
        finding >= findings.length) {
      throw StateError('There is no such finding.');
    }
    final kept = [
      for (final dispute in last.disputes)
        if (dispute.finding != finding) dispute,
    ];
    if (mark != null) kept.add(FindingDispute(finding: finding, mark: mark));
    kept.sort((a, b) => a.finding.compareTo(b.finding));
    return _copy(
      updatedAt: now,
      attempts: [
        ...attempts.take(attempts.length - 1),
        last._with(disputes: kept),
      ],
    );
  }

  LearningSession beginFollowUp(DateTime now) {
    return continueAfterFeedback(now);
  }

  LearningSession editPending(DateTime now) {
    if (stage != SessionStage.awaitingFeedback || attempts.isEmpty) {
      throw StateError('There is no pending answer to edit.');
    }
    final last = attempts.last;
    return _copy(
      stage: switch (last.kind) {
        AttemptKind.explanation => SessionStage.explaining,
        AttemptKind.followUp => SessionStage.followUp,
        AttemptKind.revision => SessionStage.revision,
        AttemptKind.transfer => SessionStage.transfer,
        AttemptKind.delayedReview => SessionStage.reviewDue,
      },
      attempts: attempts.take(attempts.length - 1).toList(),
      draft: last.text,
      usedHelp: usedHelp || last.usedHelp,
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  SessionStage get nextStage {
    if (!atResult || attempts.isEmpty) {
      throw StateError('Feedback is not available yet.');
    }
    return switch (attempts.last.kind) {
      AttemptKind.explanation =>
        hasFollowUpQuestion ? SessionStage.followUp : SessionStage.revision,
      AttemptKind.followUp => SessionStage.revision,
      AttemptKind.revision => SessionStage.transfer,
      AttemptKind.transfer ||
      AttemptKind.delayedReview => SessionStage.complete,
    };
  }

  LearningSession continueAfterFeedback(DateTime now) {
    if (stage == SessionStage.feedback && feedback == null) {
      throw StateError('Feedback is not available yet.');
    }
    return chooseNext(nextStage, now);
  }

  Set<SessionStage> get nextChoices {
    if (!atResult && stage != SessionStage.complete) return const {};
    if (attempts.isEmpty) return const {};
    return {
      SessionStage.explaining,
      if (stage != SessionStage.complete && hasFollowUpQuestion)
        SessionStage.followUp,
      SessionStage.revision,
      SessionStage.transfer,
      if (stage != SessionStage.complete) SessionStage.complete,
    };
  }

  LearningSession chooseNext(SessionStage target, DateTime now) {
    if (!nextChoices.contains(target)) {
      throw StateError('That step is not available now.');
    }
    final done = target == SessionStage.complete;
    return _copy(
      stage: target,
      updatedAt: now,
      status: done ? SessionStatus.finished : SessionStatus.active,
      clearReviewAt: true,
    );
  }

  bool get canRequestReview =>
      attempts.isNotEmpty &&
      (atResult ||
          stage == SessionStage.complete ||
          stage == SessionStage.reviewDue);

  LearningSession requestReview(DateTime at, DateTime now) {
    if (!canRequestReview) {
      throw StateError('Finish an answer before planning a review.');
    }
    final keepDraft = stage == SessionStage.reviewDue;
    return _copy(
      stage: SessionStage.reviewDue,
      reviewAt: at.toUtc(),
      draft: keepDraft ? draft : '',
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  LearningSession cancelReview(DateTime now) {
    if (stage != SessionStage.reviewDue) {
      throw StateError('No review is planned.');
    }
    return _copy(
      stage: SessionStage.complete,
      draft: '',
      usedHelp: false,
      updatedAt: now,
      status: SessionStatus.finished,
      clearReviewAt: true,
    );
  }

  LearningSession finish(DateTime now) => _copy(
    updatedAt: now,
    status: stage == SessionStage.reviewDue
        ? SessionStatus.active
        : SessionStatus.finished,
  );

  LearningSession resume(DateTime now) => status == SessionStatus.active
      ? this
      : _copy(updatedAt: now, status: SessionStatus.active);

  LearningSession archive(DateTime now) =>
      _copy(status: SessionStatus.archived, pinned: false);

  LearningSession unarchive(DateTime now, {SessionStatus? to}) => _copy(
    status: to != null && to != SessionStatus.archived
        ? to
        : stage == SessionStage.complete
        ? SessionStatus.finished
        : SessionStatus.active,
  );

  LearningSession setPinned(bool value, DateTime now) => _copy(
    pinned: value,
    status: value && isArchived ? SessionStatus.active : null,
  );

  LearningSession setBeginner(bool value) =>
      _copy(audience: value ? beginnerAudience : null, clearAudience: !value);

  static const defaultReviewQuestion =
      'Explain the central idea from memory, then give a new example.';

  String questionFor(String reviewQuestion) => switch (stage) {
    SessionStage.followUp =>
      (feedback?['followUp'] as Map?)?['question'] as String? ?? goal,
    SessionStage.transfer => transferQuestion,
    SessionStage.reviewDue => reviewQuestion,
    _ => goal,
  };

  String get currentQuestion => questionFor(defaultReviewQuestion);

  bool get reviewIsDue =>
      stage == SessionStage.reviewDue &&
      (reviewAt == null || !DateTime.now().toUtc().isBefore(reviewAt!));

  bool get reviewPlanned => stage == SessionStage.reviewDue && !reviewIsDue;

  LearningSession submitPractice(
    DateTime now, {
    String reviewQuestion = defaultReviewQuestion,
  }) {
    if (draft.trim().isEmpty) {
      throw StateError('Write your answer first.');
    }
    final kind = switch (stage) {
      SessionStage.followUp => AttemptKind.followUp,
      SessionStage.revision => AttemptKind.revision,
      SessionStage.transfer => AttemptKind.transfer,
      SessionStage.reviewDue => AttemptKind.delayedReview,
      _ => throw StateError('This stage does not accept a practice answer.'),
    };
    if (kind == AttemptKind.delayedReview &&
        reviewAt != null &&
        now.toUtc().isBefore(reviewAt!)) {
      throw StateError('The delayed review is not due yet.');
    }
    return _copy(
      stage: SessionStage.awaitingFeedback,
      attempts: [...attempts, _attempt(kind, now, questionFor(reviewQuestion))],
      draft: '',
      usedHelp: false,
      updatedAt: now,
      status: SessionStatus.active,
    );
  }

  LearningAttempt _attempt(AttemptKind kind, DateTime now, String prompt) =>
      LearningAttempt(
        kind: kind,
        text: draft.trim(),
        at: now.toUtc(),
        usedHelp: usedHelp,
        prompt: prompt,
      );

  LearningSession _copy({
    SessionStage? stage,
    String? draft,
    bool? usedHelp,
    List<LearningAttempt>? attempts,
    DateTime? updatedAt,
    DateTime? reviewAt,
    bool clearReviewAt = false,
    Map<String, dynamic>? feedback,
    SessionStatus? status,
    bool? pinned,
    String? audience,
    bool clearAudience = false,
  }) => LearningSession(
    id: id,
    title: title,
    goal: goal,
    source: source,
    sourceLabel: sourceLabel,
    sourceUrl: sourceUrl,
    transferQuestion: transferQuestion,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    stage: stage ?? this.stage,
    draft: draft ?? this.draft,
    usedHelp: usedHelp ?? this.usedHelp,
    attempts: attempts ?? this.attempts,
    reviewAt: clearReviewAt ? reviewAt : reviewAt ?? this.reviewAt,
    feedback: feedback ?? this.feedback,
    status: status ?? this.status,
    pinned: pinned ?? this.pinned,
    audience: clearAudience ? null : audience ?? this.audience,
    basedOn: basedOn,
  );

  Map<String, Object?> toJson() => {
    'schemaVersion': sessionSchemaVersion,
    'id': id,
    'title': title,
    'goal': goal,
    'source': source,
    'sourceLabel': sourceLabel,
    'sourceUrl': sourceUrl,
    'transferQuestion': transferQuestion,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'stage': stage.name,
    'draft': draft,
    'usedHelp': usedHelp,
    'attempts': attempts.map((attempt) => attempt.toJson()).toList(),
    'reviewAt': reviewAt?.toUtc().toIso8601String(),
    'feedback': feedback,
    'status': status.name,
    'pinned': pinned,
    if (audience != null) 'audience': audience,
    if (basedOn != null) 'basedOn': basedOn,
  };

  factory LearningSession.fromJson(Map<String, dynamic> json) {
    final version = json['schemaVersion'];
    if (version != 1 && version != sessionSchemaVersion) {
      throw const FormatException('Unsupported session version.');
    }
    final current = version == sessionSchemaVersion;
    return LearningSession(
      id: json['id'] as String,
      title: json['title'] as String,
      goal: json['goal'] as String,
      source: json['source'] as String,
      sourceLabel: json['sourceLabel'] as String? ?? 'Your material',
      sourceUrl: json['sourceUrl'] as String? ?? '',
      transferQuestion: json['transferQuestion'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
      stage: SessionStage.values.byName(json['stage'] as String),
      draft: json['draft'] as String,
      usedHelp: json['usedHelp'] as bool,
      attempts: (json['attempts'] as List)
          .map(
            (item) => LearningAttempt.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      reviewAt: json['reviewAt'] == null
          ? null
          : DateTime.parse(json['reviewAt'] as String).toUtc(),
      feedback: json['feedback'] == null
          ? null
          : Map<String, dynamic>.from(json['feedback'] as Map),
      status: current
          ? SessionStatus.values.byName(json['status'] as String)
          : SessionStatus.active,
      pinned: current ? json['pinned'] as bool : false,
      audience: json['audience'] == beginnerAudience ? beginnerAudience : null,
      basedOn: json['basedOn'] is String ? json['basedOn'] as String : null,
    );
  }
}
