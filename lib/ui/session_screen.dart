import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account.dart';
import '../data/assessment_client.dart';
import '../data/auto_backup.dart';
import '../data/read_aloud.dart';
import '../data/session_store.dart';
import '../data/speech.dart';
import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'export_screen.dart';
import 'l10n.dart';
import 'material_screen.dart';
import 'self_check_screen.dart';
import 'session_sheets.dart';
import 'settings_screen.dart';
import 'sign_in_button.dart';
import 'text_limit.dart';

const answerLimit = 6000;
const _counterFrom = answerLimit - 500;
const _levelHistory = 48;
const _textInset = VuseSpace.edge - VuseSpace.containerMargin;

enum _View { editor, pending, feedback, saved, waiting, complete }

enum _MenuAction { finish, revisit, stopRevisiting, newVersion, export, delete }

class SessionScreen extends StatefulWidget {
  const SessionScreen({
    super.key,
    required this.initialSession,
    required this.store,
    this.assessmentService,
    this.speechInput = const DeviceSpeechInput(),
    this.readAloud = const DeviceReadAloud(),
    this.autoBackup,
    this.googleClient = googleClientId,
    this.identity = const DeviceGoogleIdentity(),
    this.exchange = exchangeGoogleToken,
  });
  final LearningSession initialSession;
  final SessionRepository store;
  final AssessmentService? assessmentService;
  final SpeechInput speechInput;
  final ReadAloud readAloud;
  final AutoBackup? autoBackup;
  final String googleClient;
  final GoogleIdentity identity;
  final SessionExchange exchange;
  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen>
    with WidgetsBindingObserver {
  late LearningSession _session = widget.initialSession;
  late final _AnswerController _answer = _AnswerController(
    text: _session.draft,
  );
  final _scroll = ScrollController();
  final _composerKey = GlobalKey();
  Timer? _debounce;
  Timer? _retryTimer;
  DateTime? _retryAt;
  Future<void> _writes = Future.value();
  int _pendingWrites = 0;
  bool _saveFailed = false;
  bool _busy = false;
  bool _leaving = false;
  bool _deleted = false;
  String Function(AppLocalizations l10n)? _error;
  bool _offerSignIn = false;
  bool _signingIn = false;
  StreamSubscription<SpeechEvent>? _speech;
  bool _voiceAvailable = false;
  bool _dictating = false;
  bool _stopping = false;
  bool _heard = false;
  bool _voiceBlocked = false;
  String _spokenBase = '';
  String _separator = ' ';
  Completer<void>? _dictationDone;
  Timer? _stopTimer;
  String Function(AppLocalizations l10n)? _voiceMessage;
  Timer? _clock;
  DateTime? _listenSince;
  bool _listenReady = false;
  final List<double> _levels = [];
  bool _reviewHeard = false;
  bool _freshlyHeard = false;
  bool _matchesOpen = false;
  LearningSession? _parent;
  LearningSession? _newer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.speechInput.available().then((available) {
      if (available && mounted) setState(() => _voiceAvailable = true);
    }, onError: (_) {});
    _loadRelations();
  }

  Future<void> _loadRelations() async {
    LearningSession? parent;
    LearningSession? newer;
    try {
      final parentId = _session.basedOn;
      if (parentId != null) parent = await widget.store.load(parentId);
      for (final other in await widget.store.all()) {
        if (other.basedOn == _session.id &&
            (newer == null || other.createdAt.isAfter(newer.createdAt))) {
          newer = other;
        }
      }
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _parent = parent;
      _newer = newer;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
    if (state == AppLifecycleState.paused) {
      _endDictationNow();
      widget.readAloud.stop().catchError((_) {});
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _flush();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _speech?.cancel();
    _stopTimer?.cancel();
    _clock?.cancel();
    widget.readAloud.stop().catchError((_) {});
    _answer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _answering =>
      [
        SessionStage.explaining,
        SessionStage.awaitingFeedback,
        SessionStage.followUp,
        SessionStage.revision,
        SessionStage.transfer,
      ].contains(_session.stage) ||
      _session.reviewIsDue;

  Future<void> _startDictation() async {
    if (_dictating || _busy) return;
    final language = context.languageCode;
    _speech ??= widget.speechInput.events.listen(
      _onSpeech,
      onError: (_) =>
          _onSpeech(const SpeechEvent(SpeechEventType.error, code: 'failed')),
    );
    final current = _answer.text;
    _separator = language == 'zh' || language == 'ja' ? '' : ' ';
    _dictationDone = Completer<void>();
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _dictating) setState(() {});
    });
    _answer.tail = null;
    setState(() {
      _dictating = true;
      _stopping = false;
      _heard = false;
      _voiceBlocked = false;
      _voiceMessage = null;
      _listenSince = DateTime.now();
      _listenReady = false;
      _levels.clear();
      _reviewHeard = false;
      _freshlyHeard = false;
      _spokenBase = current.isEmpty || RegExp(r'\s$').hasMatch(current)
          ? current
          : '$current$_separator';
    });
    try {
      await widget.speechInput.start(language);
    } catch (_) {
      _onSpeech(const SpeechEvent(SpeechEventType.error, code: 'failed'));
    }
  }

  void _stopDictation() {
    _reviewHeard = false;
    _endDictationNow();
  }

  void _doneDictation() {
    _reviewHeard = true;
    _endDictationNow();
  }

  void _endDictationNow() {
    if (!_dictating) return;
    final visible = _answer.text.trimRight();
    if (visible != _session.draft) _onChanged(visible);
    if (_stopping) return;
    setState(() => _stopping = true);
    widget.speechInput.stop().catchError((_) {
      _onSpeech(const SpeechEvent(SpeechEventType.stopped));
    });
    _stopTimer?.cancel();
    _stopTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _dictating) _finishDictation(_voiceMessage);
    });
  }

  void _onSpeech(SpeechEvent event) {
    if (!mounted || !_dictating) return;
    switch (event.type) {
      case SpeechEventType.listening:
        if (!_listenReady) {
          setState(() {
            _listenReady = true;
            _listenSince = DateTime.now();
          });
        }
      case SpeechEventType.level:
        setState(() {
          _levels.add(event.level);
          if (_levels.length > _levelHistory) _levels.removeAt(0);
        });
      case SpeechEventType.partial:
        _showSpoken(event.text, commit: false);
      case SpeechEventType.result:
        _showSpoken(event.text, commit: true);
      case SpeechEventType.stopped:
        _finishDictation(
          _heard || _stopping
              ? _voiceMessage
              : (l10n) => l10n.voiceNothingHeard,
        );
      case SpeechEventType.error:
        _finishDictation(
          (l10n) => switch (event.code) {
            'permission' => l10n.voicePermission,
            'permission_blocked' => l10n.voicePermissionBlocked,
            'network' => l10n.voiceNetwork,
            'busy' => l10n.voiceBusy,
            'language' => l10n.voiceLanguage,
            'language_pending' => l10n.voiceLanguagePending,
            _ => l10n.voiceFailed,
          },
          blocked: event.code == 'permission_blocked',
        );
    }
  }

  void _showSpoken(String text, {required bool commit}) {
    final spoken = text.trim();
    if (spoken.isEmpty) return;
    final combined = '$_spokenBase$spoken';
    final visible = boundText(combined, answerLimit);
    _answer.tail = !commit && _spokenBase.length < visible.length
        ? _spokenBase.length
        : null;
    _answer.value = TextEditingValue(
      text: visible,
      selection: TextSelection.collapsed(offset: visible.length),
    );
    _heard = true;
    if (combined.length > answerLimit) {
      _endDictationNow();
      setState(() => _voiceMessage = (l10n) => l10n.voiceLimit);
      return;
    }
    if (commit) {
      _spokenBase = visible.length < answerLimit
          ? '$visible$_separator'
          : visible;
      _onChanged(visible);
      if (_stopping) _flush();
    } else {
      setState(() {});
    }
    _followTranscript();
  }

  void _followTranscript([int passes = 2]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _composerKey.currentContext;
      if (!mounted || !_dictating || target == null) return;
      Scrollable.ensureVisible(
        target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      if (passes > 1) {
        WidgetsBinding.instance.scheduleFrame();
        _followTranscript(passes - 1);
      }
    });
  }

  void _finishDictation(
    String Function(AppLocalizations l10n)? message, {
    bool blocked = false,
  }) {
    _answer.tail = null;
    final visible = _answer.text.trimRight();
    if (visible != _answer.text) {
      _answer.value = TextEditingValue(
        text: visible,
        selection: TextSelection.collapsed(offset: visible.length),
      );
    }
    final wasStopping = _stopping;
    _stopTimer?.cancel();
    _clock?.cancel();
    setState(() {
      _dictating = false;
      _stopping = false;
      _voiceMessage = message;
      _voiceBlocked = blocked;
      _freshlyHeard = _reviewHeard && _heard && visible.isNotEmpty;
      _reviewHeard = false;
    });
    if (visible != _session.draft) {
      _onChanged(visible);
      if (wasStopping) _flush();
    }
    if (!(_dictationDone?.isCompleted ?? true)) _dictationDone!.complete();
  }

  Future<bool> _save(LearningSession snapshot) async {
    if (_deleted) return false;
    _pendingWrites++;
    if (mounted) setState(() {});
    bool succeeded = false;
    final job = _writes.then((_) async {
      try {
        if (_deleted) return;
        if (!await widget.store.update(snapshot)) {
          _deleted = true;
          _debounce?.cancel();
          _retryTimer?.cancel();
          return;
        }
        _saveFailed = false;
        succeeded = true;
      } catch (_) {
        _saveFailed = true;
      } finally {
        _pendingWrites--;
        if (mounted) setState(() {});
      }
    });
    _writes = job;
    await job;
    return succeeded;
  }

  Future<bool> _flush() {
    _debounce?.cancel();
    _debounce = null;
    return _save(_session);
  }

  void _onChanged(String value) {
    if (_deleted) return;
    setState(() {
      final now = DateTime.now();
      final next = _session.saveDraft(value, now);
      _session = next.isActive ? next : next.resume(now);
      _error = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _debounce = null;
      _save(_session);
    });
  }

  bool _leftDeleted = false;

  Future<void> _leaveDeleted() async {
    if (!mounted || _leftDeleted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _leftDeleted = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = context.l10n.libraryDeleted;
    Navigator.pop(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkStillStored() async {
    if (_deleted) return _leaveDeleted();
    try {
      if (await widget.store.load(_session.id) == null) {
        _deleted = true;
        _debounce?.cancel();
        _retryTimer?.cancel();
        await _leaveDeleted();
      }
    } catch (_) {}
  }

  Future<void> _back({bool finish = false}) async {
    if (_deleted && !_leaving) {
      _leaving = true;
      return _leaveDeleted();
    }
    if (_leaving || _deleted) return;
    _leaving = true;
    if (_dictating) {
      _endDictationNow();
      await _dictationDone?.future;
      if (!mounted) return;
    }
    if (finish) _session = _session.finish(DateTime.now());
    final saved = await _flush();
    if (!mounted) return;
    if (_deleted) return _leaveDeleted();
    _leaving = false;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _error = (l10n) => l10n.unsavedLeave);
    }
  }

  Future<void> _openSource({String highlight = ''}) async {
    _session = _session.saveDraft(
      _session.draft,
      DateTime.now(),
      helpUsed: true,
    );
    await _flush();
    if (!mounted) return;
    await showSource(
      context,
      title: _session.title,
      source: _session.source,
      label: _session.sourceLabel,
      url: _session.sourceUrl,
      highlight: highlight,
      readAloud: widget.readAloud,
    );
  }

  Future<void> _setBeginner(bool value) async {
    if (_busy || _deleted || _leaving) return;
    setState(() => _session = _session.setBeginner(value));
    final saved = await _save(_session);
    if (!mounted || saved) return;
    setState(() => _error = (l10n) => l10n.stepNotSaved);
  }

  Future<void> _newVersion() async {
    if (_busy || _dictating || _leaving || _deleted) return;
    if (!await _flush()) {
      if (mounted && !_deleted) {
        setState(() => _error = (l10n) => l10n.unsavedLeave);
      }
      return;
    }
    if (!mounted) return;
    final created = await Navigator.push<LearningSession>(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialScreen(store: widget.store, basedOn: _session),
      ),
    );
    if (created != null && mounted) Navigator.pop(context, created);
  }

  Future<void> _openRelated(LearningSession target) async {
    if (_busy || _dictating || _leaving || _deleted) return;
    final messenger = ScaffoldMessenger.of(context);
    final gone = context.l10n.libraryDeleted;
    if (!await _flush()) {
      if (mounted && !_deleted) {
        setState(() => _error = (l10n) => l10n.unsavedLeave);
      }
      return;
    }
    if (!mounted) return;
    LearningSession? latest;
    try {
      latest = await widget.store.load(target.id);
    } catch (_) {}
    if (!mounted) return;
    if (latest == null) {
      messenger.showSnackBar(SnackBar(content: Text(gone)));
      await _loadRelations();
      return;
    }
    _leaving = true;
    Navigator.pop(context, latest);
  }

  List<Widget> _relations(BuildContext context) {
    final l10n = context.l10n;
    return [
      if (_parent case final parent?)
        _quietAction(
          key: const Key('based-on-link'),
          icon: Icons.history_edu_outlined,
          label: l10n.sessionBasedOn,
          onPressed: _busy ? null : () => _openRelated(parent),
        ),
      if (_newer case final newer?)
        _quietAction(
          key: const Key('newer-version-link'),
          icon: Icons.update,
          label: l10n.sessionNewerVersion,
          onPressed: _busy ? null : () => _openRelated(newer),
        ),
    ];
  }

  Widget _audienceRow(BuildContext context) {
    final l10n = context.l10n;
    final on = _session.forBeginner;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: _textInset),
          child: FilterChip(
            key: const Key('audience-chip'),
            label: Text(l10n.audienceBeginner),
            selected: on,
            onSelected: _busy ? null : _setBeginner,
          ),
        ),
        if (on) ...[
          const SizedBox(height: 8),
          _inset(
            Text(
              l10n.audienceBeginnerHint,
              key: const Key('audience-hint'),
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: VuseColors.onSurfaceVariant),
            ),
          ),
        ],
      ],
    );
  }

  Future<AssessmentService> _service(String language) async =>
      widget.assessmentService ??
      AccountAssessmentService(
        store: widget.store,
        baseUrl: await widget.store.setting('apiBase') ?? defaultApiBase,
        language: language,
      );

  Future<void> _check() async {
    if (_busy || _retryBlocked || _dictating || _signingIn) return;
    final language = context.languageCode;
    final reviewQuestion = context.l10n.reviewQuestion;
    FocusScope.of(context).unfocus();
    _debounce?.cancel();
    _debounce = null;
    setState(() {
      _busy = true;
      _error = null;
      _offerSignIn = false;
      _voiceMessage = null;
      _voiceBlocked = false;
      _freshlyHeard = false;
      _matchesOpen = false;
    });
    try {
      if (_session.stage != SessionStage.awaitingFeedback) {
        final draft = _session.saveDraft(_answer.text, DateTime.now());
        _session = draft.stage == SessionStage.explaining
            ? draft.submitExplanation(DateTime.now())
            : draft.submitPractice(
                DateTime.now(),
                reviewQuestion: reviewQuestion,
              );
        _answer.clear();
      }
      final pending = _session;
      if (!await _save(pending)) throw StateError('save');
      final attempt = pending.attempts.last;
      final service = await _service(language);
      final feedback = validateFeedback(
        await service.assess(
          source: pending.source,
          goal: attempt.prompt,
          answer: attempt.text,
          audience: pending.audience,
        ),
        source: pending.source,
        answer: attempt.text,
      );
      if (!mounted || _leaving) return;
      _session = pending.attachFeedback(feedback, attempt.text, DateTime.now());
      await _save(_session);
      if (mounted) {
        setState(() {});
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } on AssessmentFailure catch (failure) {
      if (mounted &&
          failure.code == 'signed_out' &&
          widget.googleClient.isNotEmpty) {
        setState(() => _offerSignIn = true);
      } else if (mounted) {
        _retryTimer?.cancel();
        setState(() {
          _error = (l10n) {
            final message = assessmentMessage(l10n, failure);
            return switch (failure.spent) {
              true => l10n.checkFailedCounted(message),
              false => l10n.checkFailedNotCounted(message),
              null => message,
            };
          };
          _retryAt = failure.retryAt;
        });
        if (_retryAt != null) {
          final delay = _retryAt!.difference(DateTime.now());
          _retryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
            if (mounted) setState(() => _retryAt = null);
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = (l10n) => l10n.stepFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _retryBlocked =>
      _retryAt != null && DateTime.now().isBefore(_retryAt!);

  String _retryLabel(BuildContext context) {
    final at = _retryAt!.toLocal();
    final now = DateTime.now();
    final time =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}:${at.second.toString().padLeft(2, '0')}';
    return context.l10n.tryAgainAt(
      at.year == now.year && at.month == now.month && at.day == now.day
          ? time
          : '${shortDate(context, at)} $time',
    );
  }

  Future<void> _continue() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = _session.continueAfterFeedback(DateTime.now());
    _session = next;
    final saved = await _save(next);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = saved ? null : (l10n) => l10n.stepNotSaved;
    });
    if (saved && _scroll.hasClients) _scroll.jumpTo(0);
  }

  _View get _view => switch (_session.stage) {
    SessionStage.awaitingFeedback => _View.pending,
    SessionStage.feedback => _View.feedback,
    SessionStage.saved => _View.saved,
    SessionStage.complete => _View.complete,
    SessionStage.reviewDue when !_session.reviewIsDue => _View.waiting,
    _ => _View.editor,
  };

  String _nextLabel(AppLocalizations l10n) => switch (_session.nextStage) {
    SessionStage.followUp => l10n.continueAnswer,
    SessionStage.revision => l10n.continueRevise,
    SessionStage.transfer => l10n.continueNewExample,
    _ => l10n.sessionWrapUp,
  };

  Future<void> _apply(LearningSession next, {bool clearAnswer = false}) async {
    _debounce?.cancel();
    _debounce = null;
    if (clearAnswer) _answer.tail = null;
    setState(() {
      _session = next;
      if (clearAnswer) _answer.clear();
      _error = null;
      _voiceMessage = null;
      _voiceBlocked = false;
      _freshlyHeard = false;
      _matchesOpen = false;
    });
    final saved = await _save(next);
    if (!mounted) return;
    setState(() => _error = saved ? null : (l10n) => l10n.stepNotSaved);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _saveWithoutCheck() async {
    if (_busy || _dictating || _deleted) return;
    final reviewQuestion = context.l10n.reviewQuestion;
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final draft = _session.saveDraft(_answer.text, now);
    if (!draft.acceptsAnswer || draft.draft.trim().isEmpty) return;
    await _apply(
      draft.saveWithoutCheck(now, reviewQuestion: reviewQuestion),
      clearAnswer: true,
    );
  }

  Future<void> _signInAndCheck() async {
    if (_signingIn || _busy) return;
    setState(() {
      _signingIn = true;
      _error = null;
    });
    Account? account;
    String Function(AppLocalizations l10n)? problem;
    try {
      account = await signInWithGoogle(
        store: widget.store,
        baseUrl: await widget.store.setting('apiBase') ?? defaultApiBase,
        clientId: widget.googleClient,
        identity: widget.identity,
        exchange: widget.exchange,
      );
    } on SignInException catch (error) {
      problem = (l10n) => signInMessage(l10n, error.problem);
    } catch (_) {
      problem = (l10n) => l10n.accountFailed;
    }
    if (!mounted) return;
    setState(() {
      _signingIn = false;
      _error = problem;
    });
    if (account != null) await _check();
  }

  Future<void> _keepWithoutCheck() async {
    if (_busy || _deleted) return;
    final reviewQuestion = context.l10n.reviewQuestion;
    final now = DateTime.now();
    final compared = _session.attempts.lastOrNull?.selfCheck;
    LearningSession next;
    try {
      next = _session
          .editPending(now)
          .saveWithoutCheck(now, reviewQuestion: reviewQuestion);
      if (compared != null) next = next.recordSelfCheck(compared, now);
    } catch (_) {
      setState(() => _error = (l10n) => l10n.stepFailed);
      return;
    }
    await _apply(next, clearAnswer: true);
  }

  Future<void> _checkSaved() async {
    if (_busy || _retryBlocked || _deleted) return;
    setState(() => _session = _session.requestCheck(DateTime.now()));
    await _check();
  }

  Future<bool> _recordSelfCheck(SelfCheck check) async {
    if (!mounted || _deleted || !_session.atResult) return false;
    final LearningSession next;
    try {
      next = _session.recordSelfCheck(check, DateTime.now());
    } catch (_) {
      return false;
    }
    setState(() => _session = next);
    return _save(next);
  }

  Future<void> _compare() async {
    if (_busy || _deleted || !_session.atResult) return;
    final attempt = _session.attempts.last;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SelfCheckScreen(
          source: _session.source,
          answer: attempt.text,
          initial: attempt.selfCheck,
          onSave: _recordSelfCheck,
        ),
      ),
    );
  }

  Future<void> _chooseStep([SessionStage? picked]) async {
    if (_busy || _dictating || _leaving || _deleted) return;
    var target = picked;
    if (target == null) {
      final others = [
        for (final stage in _session.nextChoices)
          if (!_session.atResult || stage != _session.nextStage) stage,
      ];
      if (others.isEmpty) return;
      target = await showNextStepSheet(context, choices: others);
    }
    if (target == null || !mounted || _deleted || _leaving) return;
    if (!_session.nextChoices.contains(target)) return;
    await _apply(_session.chooseNext(target, DateTime.now()));
  }

  Future<void> _dispute(_Claim claim) async {
    if (_busy || _deleted || _leaving) return;
    if (_session.stage != SessionStage.feedback) return;
    final current = _session.attempts.last.disputeFor(claim.index);
    final choice = await showDisputeSheet(
      context,
      quote: claim.quote.isNotEmpty ? claim.quote : claim.explanation,
      current: current,
    );
    if (choice == null || !mounted || _deleted || _leaving) return;
    if (_session.stage != SessionStage.feedback) return;
    final LearningSession next;
    try {
      next = _session.setDispute(claim.index, switch (choice) {
        DisputeChoice.disagree => DisputeMark.disagree,
        DisputeChoice.unclear => DisputeMark.unclear,
        DisputeChoice.clear => null,
      }, DateTime.now());
    } catch (_) {
      setState(() => _error = (l10n) => l10n.stepFailed);
      return;
    }
    setState(() => _session = next);
    final saved = await _save(next);
    if (!mounted || saved) return;
    setState(() => _error = (l10n) => l10n.stepNotSaved);
  }

  Future<void> _export() async {
    if (_busy || _leaving || _deleted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ExportScreen(session: _session)),
    );
  }

  Future<void> _revisitLater() async {
    if (_busy || _dictating || _deleted || !_session.canRequestReview) {
      return;
    }
    final day = await showRevisitSheet(
      context,
      current: _session.reviewPlanned ? _session.reviewAt : null,
    );
    if (day == null || !mounted || _deleted || !_session.canRequestReview) {
      return;
    }
    await _apply(_session.requestReview(day, DateTime.now()));
  }

  Future<void> _stopRevisiting() async {
    if (_busy || _dictating || _deleted) return;
    if (_session.stage != SessionStage.reviewDue) return;
    final confirmed = await confirmStopRevisiting(
      context,
      draft: _session.draft.trim().isNotEmpty,
    );
    if (!confirmed || !mounted || _deleted) return;
    if (_session.stage != SessionStage.reviewDue) return;
    await _apply(_session.cancelReview(DateTime.now()), clearAnswer: true);
  }

  Future<void> _delete() async {
    if (_busy || _dictating || _leaving || _deleted) return;
    final confirmed = await confirmDeleteSession(context);
    if (!confirmed || !mounted || _leaving || _deleted) return;
    _leaving = true;
    _deleted = true;
    _debounce?.cancel();
    _debounce = null;
    _retryTimer?.cancel();
    await _writes;
    try {
      await widget.store.delete(_session.id);
    } catch (_) {
      _deleted = false;
      _leaving = false;
      if (!mounted) return;
      setState(() => _error = (l10n) => l10n.deleteSessionFailed);
      await _flush();
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  void _onMenu(_MenuAction action) {
    switch (action) {
      case _MenuAction.finish:
        _back(finish: true);
      case _MenuAction.revisit:
        _revisitLater();
      case _MenuAction.stopRevisiting:
        _stopRevisiting();
      case _MenuAction.newVersion:
        _newVersion();
      case _MenuAction.export:
        _export();
      case _MenuAction.delete:
        _delete();
    }
  }

  Widget _quietAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Key? key,
  }) => Padding(
    padding: const EdgeInsetsDirectional.only(start: _textInset - 12),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: key,
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final view = _view;
    final editing = view == _View.editor;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.saveAndGoBack,
            onPressed: _back,
            icon: const BackButtonIcon(),
          ),
          titleSpacing: 4,
          title: Text(
            _session.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium!
                .copyWith(color: VuseColors.onSurface),
          ),
          actions: [
            if (!editing)
              IconButton(
                tooltip: l10n.readSourceAgain,
                onPressed: _busy ? null : _openSource,
                icon: const Icon(Icons.menu_book_outlined),
              ),
            IconButton(
              tooltip: l10n.attemptHistory,
              onPressed: _history,
              icon: const Icon(Icons.history),
            ),
            PopupMenuButton<_MenuAction>(
              key: const Key('session-menu'),
              tooltip: l10n.sessionMore,
              enabled: !_busy && !_dictating && !_leaving,
              icon: const Icon(Icons.more_vert),
              onSelected: _onMenu,
              itemBuilder: (context) => [
                if (_session.stage != SessionStage.reviewDue)
                  PopupMenuItem(
                    value: _MenuAction.finish,
                    child: Text(l10n.designFeedbackFinish),
                  ),
                if (_session.canRequestReview)
                  PopupMenuItem(
                    value: _MenuAction.revisit,
                    child: Text(l10n.sessionRevisitLater),
                  ),
                if (_session.stage == SessionStage.reviewDue)
                  PopupMenuItem(
                    value: _MenuAction.stopRevisiting,
                    child: Text(l10n.sessionStopRevisiting),
                  ),
                PopupMenuItem(
                  value: _MenuAction.newVersion,
                  child: Text(l10n.sessionNewVersion),
                ),
                PopupMenuItem(
                  value: _MenuAction.export,
                  child: Text(l10n.sessionShareMarkdown),
                ),
                PopupMenuItem(
                  value: _MenuAction.delete,
                  child: Text(l10n.sessionDelete),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: _Page(
            controller: _scroll,
            children: [
              ...switch (view) {
                _View.feedback => _feedbackView(context),
                _View.saved => _savedView(context),
                _View.waiting => _waitingView(context),
                _View.pending => _pendingView(context),
                _View.complete => _completeView(context),
                _View.editor => _editorView(context),
              },
              ..._relations(context),
              if (_offerSignIn) ...[
                const SizedBox(height: 20),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(
                    l10n.checkSignInBody,
                    action: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: GoogleSignInButton(
                        key: const Key('check-sign-in'),
                        signingIn: _signingIn,
                        onPressed: _busy ? null : _signInAndCheck,
                      ),
                    ),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 20),
                Notice(
                  _error!(l10n),
                  error: true,
                  action: TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            await Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SettingsScreen(
                                  store: widget.store,
                                  autoBackup: widget.autoBackup,
                                ),
                              ),
                            );
                            await _checkStillStored();
                          },
                    child: Text(l10n.connectionSettings),
                  ),
                ),
              ],
              if (_saveFailed) ...[
                const SizedBox(height: 16),
                Notice(
                  l10n.changesNotSaved,
                  error: true,
                  action: TextButton(
                    onPressed: _flush,
                    child: Text(l10n.retrySaving),
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                VuseSpace.containerMargin,
                8,
                VuseSpace.containerMargin,
                12,
              ),
              child: _footer(context, view),
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, _View view) {
    final l10n = context.l10n;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final editing = view == _View.editor;
    final height = keyboard ? 56.0 : (editing ? 72.0 : 80.0);
    if (view == _View.complete) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LButton(
            key: const Key('complete-revisit'),
            label: l10n.sessionRevisitLater,
            height: height,
            onPressed: _busy || _leaving ? null : _revisitLater,
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: _busy || _leaving ? null : _back,
              child: Text(l10n.backToToday),
            ),
          ),
        ],
      );
    }
    final checking = editing || view == _View.pending;
    final VoidCallback? action =
        _busy || _dictating || (checking && _retryBlocked)
        ? null
        : switch (view) {
            _View.waiting => _back,
            _View.feedback || _View.saved => _continue,
            _View.pending => _check,
            _ => _answer.text.trim().isNotEmpty ? _check : null,
          };
    final label = checking && _busy
        ? l10n.checking
        : checking && _retryBlocked
        ? _retryLabel(context)
        : switch (view) {
            _View.waiting => l10n.backToToday,
            _View.feedback || _View.saved => _nextLabel(l10n),
            _View.pending => l10n.tryCheckingAgain,
            _ => l10n.checkMyExplanation,
          };
    final quiet = editing && !keyboard && !_dictating;
    final extras = [
      if (quiet && _session.acceptsAnswer && _answer.text.trim().isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Center(
            child: TextButton(
              key: const Key('save-without-check'),
              onPressed: _busy ? null : _saveWithoutCheck,
              child: Text(l10n.sessionSaveWithoutCheck),
            ),
          ),
        ),
      if (quiet)
        const _ChecksLeft(
          padding: EdgeInsets.only(top: 4),
          align: TextAlign.center,
        ),
    ];
    if (editing && (_voiceAvailable || _dictating)) {
      final row = Row(
        key: const ValueKey('voice-row'),
        children: [
          Flexible(
            flex: _dictating ? 1 : 0,
            fit: FlexFit.tight,
            child: MergeSemantics(
              child: _dictating
                  ? LButton(
                      key: const Key('voice-stop'),
                      label: _stopping ? l10n.voiceStopping : l10n.voiceStop,
                      icon: Icons.stop_rounded,
                      height: height,
                      onPressed: _stopping ? null : _stopDictation,
                    )
                  : Semantics(
                      hint: l10n.voicePrivacy,
                      child: Tooltip(
                        message: l10n.voiceStart,
                        excludeFromSemantics: true,
                        child: OutlinedButton(
                          key: const Key('voice-start'),
                          onPressed: _busy ? null : _startDictation,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: VuseColors.surfaceContainerHigh,
                            foregroundColor: VuseColors.primary,
                            side: BorderSide.none,
                            shape: const CircleBorder(),
                            minimumSize: Size.square(height),
                            fixedSize: Size.square(height),
                            padding: EdgeInsets.zero,
                          ),
                          child: Icon(
                            Icons.mic_none_rounded,
                            size: 28,
                            semanticLabel: l10n.voiceStart,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _dictating
                ? XLButton(
                    key: const Key('voice-done'),
                    label: l10n.designSessionDone,
                    icon: Icons.check_rounded,
                    height: height,
                    onPressed: _stopping ? null : _doneDictation,
                  )
                : XLButton(label: label, onPressed: action, height: height),
          ),
        ],
      );
      final notes = [
        if (_voiceMessage != null)
          Semantics(
            liveRegion: true,
            container: true,
            child: Notice(
              _voiceMessage!(l10n),
              error: _voiceBlocked,
              action: _voiceBlocked
                  ? TextButton(
                      onPressed: () =>
                          widget.speechInput.openSettings().catchError((_) {}),
                      child: Text(l10n.voiceOpenSettings),
                    )
                  : null,
            ),
          ),
        if (_dictating)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.voiceListening,
              style: VuseType.meta.copyWith(
                height: 1.4,
                color: VuseColors.onSurfaceVariant,
              ),
            ),
          ),
      ];
      final media = MediaQuery.of(context);
      final room =
          media.size.height - media.viewInsets.bottom - media.padding.vertical;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(72.0, room * 0.25),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < notes.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        notes[i],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          row,
          ...extras,
        ],
      );
    }
    final primary = XLButton(label: label, onPressed: action, height: height);
    if (editing && extras.isNotEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [primary, ...extras],
      );
    }
    if (view != _View.feedback && view != _View.saved) return primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        primary,
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            TextButton(
              key: const Key('choose-step'),
              onPressed: _busy || _leaving ? null : () => _chooseStep(),
              child: Text(l10n.sessionChooseStep),
            ),
            TextButton(
              key: const Key('finish-for-now'),
              onPressed: _busy || _leaving ? null : () => _back(finish: true),
              child: Text(l10n.designFeedbackFinish),
            ),
          ],
        ),
      ],
    );
  }

  ({FindingKind kind, String quote})? _previousClaim() {
    if (_session.stage != SessionStage.followUp &&
        _session.stage != SessionStage.revision) {
      return null;
    }
    final findings = _findingsOf(_session.feedback);
    for (final wanted in ['revise', 'unverified']) {
      for (final finding in findings) {
        final quote = finding['answerQuote'];
        if (finding['kind'] == wanted && quote is String && quote.isNotEmpty) {
          return (kind: findingKindFor(wanted), quote: quote);
        }
      }
    }
    return null;
  }

  List<Widget> _editorView(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final claim = _previousClaim();
    return [
      const SizedBox(height: 8),
      if (claim != null) ...[
        _inset(_YouWroteEntry(kind: claim.kind, quote: claim.quote)),
        const SizedBox(height: 32),
      ],
      _inset(_Speaker(label: TextSpan(text: stageLabel(l10n, _session.stage)))),
      const SizedBox(height: 12),
      _inset(_Prompt(_session.questionFor(l10n.reviewQuestion))),
      const SizedBox(height: 14),
      _inset(
        Text(
          switch (_session.stage) {
            SessionStage.revision => l10n.revisionHint,
            SessionStage.transfer => l10n.transferHint,
            SessionStage.reviewDue => l10n.reviewHint,
            _ => l10n.explainHint,
          },
          style: text.bodyMedium!.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 12),
      _audienceRow(context),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: _textInset - 12),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _openSource,
            icon: const Icon(Icons.menu_book_outlined, size: 20),
            label: Text(l10n.readSourceAgain),
          ),
        ),
      ),
      const SizedBox(height: 12),
      KeyedSubtree(key: _composerKey, child: _composer(context)),
      if (_session.usedHelp) ...[
        const SizedBox(height: 12),
        _inset(
          _MetaLine(icon: Icons.visibility_outlined, text: l10n.helpUsedNotice),
        ),
      ],
      if (_session.stage == SessionStage.revision &&
          _session.attempts.isNotEmpty) ...[
        const SizedBox(height: 20),
        _FirstExplanation(text: _session.attempts.first.text),
      ],
      const SizedBox(height: 24),
      _inset(
        Text(
          l10n.checkDisclaimer,
          style: text.bodySmall!.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
    ];
  }

  Widget _composer(BuildContext context) {
    final l10n = context.l10n;
    final listening = _dictating;
    final style = VuseType.content.copyWith(
      fontSize: listening ? 26 : 19,
      height: listening ? 1.28 : 1.45,
      letterSpacing: listening ? -0.2 : 0,
      color: VuseColors.onSurface,
    );
    final saving = _debounce != null || _pendingWrites > 0;
    final length = _answer.text.length;
    final meta = VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant);
    return Material(
      color: VuseColors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.container),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          20,
          18,
          20,
          listening ? 20 : 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (listening) ...[
              _ListeningHeader(since: _listenSince ?? DateTime.now()),
              const SizedBox(height: 18),
            ] else if (_freshlyHeard) ...[
              SectionLabel(l10n.designSessionHeard),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const Key('answer-field'),
              controller: _answer,
              onChanged: (value) {
                if (!_voiceBlocked) _voiceMessage = null;
                _freshlyHeard = false;
                _onChanged(value);
              },
              readOnly: _dictating,
              minLines: listening ? 2 : 6,
              maxLines: null,
              maxLength: answerLimit,
              buildCounter: (
                context, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
              inputFormatters: const [BoundedTextFormatter(answerLimit)],
              textCapitalization: TextCapitalization.sentences,
              style: style,
              cursorColor: VuseColors.primary,
              decoration: InputDecoration(
                hintText: l10n.answerHint,
                hintStyle: style.copyWith(
                  color: VuseColors.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            if (listening && _levels.isNotEmpty) ...[
              const SizedBox(height: 18),
              _LevelMeter(levels: _levels),
            ],
            if (!listening) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    _saveFailed
                        ? Icons.error_outline
                        : saving
                        ? Icons.sync
                        : Icons.cloud_done_outlined,
                    size: 16,
                    color: _saveFailed
                        ? Theme.of(context).colorScheme.error
                        : VuseColors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _saveFailed
                          ? l10n.notSavedYet
                          : saving
                          ? l10n.savingOnDevice
                          : l10n.draftSaved,
                      style: meta,
                    ),
                  ),
                  if (length >= _counterFrom)
                    Text(
                      l10n.designSessionCounter(length, answerLimit),
                      style: meta.copyWith(
                        color: length >= answerLimit
                            ? VuseColors.revisit
                            : VuseColors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _pendingView(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final attempt = _session.attempts.last;
    final checking = l10n.designSessionCheckingAgainst(_session.title);
    final parts = sentenceParts(checking, _session.title);
    return [
      const SizedBox(height: 8),
      _StatusRow(
        leading: _busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Icon(
                Icons.cloud_done_outlined,
                size: 20,
                color: VuseColors.primary,
              ),
        label: _busy
            ? TextSpan(
                children: [
                  for (var i = 0; i < parts.length; i++)
                    TextSpan(
                      text: parts[i],
                      style: i == 1
                          ? VuseType.content.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w400,
                            )
                          : null,
                    ),
                ],
              )
            : TextSpan(text: l10n.designSessionNotChecked),
      ),
      const SizedBox(height: 20),
      _inset(
        Text(
          _busy ? l10n.pendingBusyBody : l10n.pendingIdleBody,
          style: text.bodyMedium!.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 28),
      _inset(SectionLabel(l10n.yourAnswer)),
      const SizedBox(height: 10),
      _inset(
        SelectableText(
          attempt.text,
          style: VuseType.pullQuote.copyWith(color: VuseColors.onSurface),
        ),
      ),
      const SizedBox(height: 16),
      _inset(
        _MetaLine(
          icon: attempt.usedHelp
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          text: attempt.usedHelp ? l10n.helpUsedAttempt : l10n.noHelpAttempt,
        ),
      ),
      if (!_busy) ...[
        const SizedBox(height: 12),
        _audienceRow(context),
        const SizedBox(height: 4),
        _quietAction(
          icon: Icons.edit_outlined,
          label: l10n.editAnswer,
          onPressed: _editPending,
        ),
        _quietAction(
          key: const Key('keep-without-check'),
          icon: Icons.bookmark_add_outlined,
          label: l10n.sessionKeepWithoutCheck,
          onPressed: _keepWithoutCheck,
        ),
      ],
    ];
  }

  List<Widget> _comparison(BuildContext context, LearningAttempt attempt) {
    final l10n = context.l10n;
    final check = attempt.selfCheck;
    if (check == null) {
      return [
        _quietAction(
          key: const Key('compare-source'),
          icon: Icons.edit_note,
          label: l10n.sessionCompare,
          onPressed: _busy ? null : _compare,
        ),
      ];
    }
    final counts = [
      (SelfMark.covered, l10n.sessionCoveredCount),
      (SelfMark.missed, l10n.sessionMissedCount),
      (SelfMark.different, l10n.sessionDifferentCount),
    ];
    return [
      _inset(
        Semantics(
          header: true,
          child: SectionLabel(l10n.sessionYourComparison),
        ),
      ),
      const SizedBox(height: 12),
      _inset(
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (mark, label) in counts)
              if (check.count(mark) > 0) LearnerChip(label(check.count(mark))),
          ],
        ),
      ),
      if (check.note.trim().isNotEmpty) ...[
        const SizedBox(height: 14),
        _inset(
          Text(
            check.note,
            style: VuseType.content.copyWith(
              fontSize: 17,
              height: 1.45,
              fontStyle: FontStyle.italic,
              color: VuseColors.onSurface,
            ),
          ),
        ),
      ],
      const SizedBox(height: 8),
      _quietAction(
        key: const Key('compare-source'),
        icon: Icons.edit_note,
        label: l10n.sessionEditComparison,
        onPressed: _busy ? null : _compare,
      ),
    ];
  }

  List<Widget> _whatStayed(BuildContext context) {
    final attempts = _session.attempts;
    final review = attempts.lastOrNull;
    if (review == null ||
        review.kind != AttemptKind.delayedReview ||
        !_session.atResult) {
      return const [];
    }
    LearningAttempt? earlier;
    for (final attempt in attempts.take(attempts.length - 1)) {
      if (attempt.kind == AttemptKind.explanation) earlier = attempt;
    }
    if (earlier == null) return const [];
    final l10n = context.l10n;
    final meta = VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant);
    final body = VuseType.contentBody.copyWith(color: VuseColors.onSurface);
    return [
      _inset(
        Semantics(header: true, child: SectionLabel(l10n.whatStayedTitle)),
      ),
      const SizedBox(height: 12),
      Material(
        key: const Key('what-stayed'),
        color: VuseColors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VuseRadius.card),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.whatStayedEarlier(shortDate(context, earlier.at)),
                style: meta,
              ),
              const SizedBox(height: 6),
              SelectableText(earlier.text, style: body),
              const SizedBox(height: 20),
              Text(
                l10n.whatStayedNow(shortDate(context, review.at)),
                style: meta,
              ),
              const SizedBox(height: 6),
              SelectableText(review.text, style: body),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      _inset(
        Text(
          l10n.whatStayedBody,
          style: Theme.of(context).textTheme.bodyMedium!
              .copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
    ];
  }

  List<Widget> _savedView(BuildContext context) {
    final l10n = context.l10n;
    final attempt = _session.attempts.last;
    final stayed = _whatStayed(context);
    return [
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        container: true,
        child: _StatusRow(
          leading: Icon(
            Icons.bookmark_added_outlined,
            size: 20,
            color: VuseColors.primary,
          ),
          label: TextSpan(
            text: l10n.sessionSavedAt(shortDateTime(context, attempt.at)),
          ),
        ),
      ),
      const SizedBox(height: 28),
      if (stayed.isNotEmpty)
        ...stayed
      else ...[
        _inset(SectionLabel(l10n.yourAnswer)),
        const SizedBox(height: 10),
        _inset(
          SelectableText(
            attempt.text,
            style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
          ),
        ),
      ],
      const SizedBox(height: 16),
      _inset(
        _MetaLine(
          icon: attempt.usedHelp
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          text: attempt.usedHelp ? l10n.helpUsedAttempt : l10n.noHelpAttempt,
        ),
      ),
      const SizedBox(height: 28),
      ..._comparison(context, attempt),
      const SizedBox(height: 8),
      _audienceRow(context),
      const SizedBox(height: 4),
      _quietAction(
        key: const Key('check-with-ai'),
        icon: Icons.fact_check_outlined,
        label: _retryBlocked ? _retryLabel(context) : l10n.sessionCheckWithAi,
        onPressed: _busy || _retryBlocked ? null : _checkSaved,
      ),
      _inset(const _ChecksLeft()),
    ];
  }

  List<Widget> _completeView(BuildContext context) {
    final l10n = context.l10n;
    final attempts = _session.attempts;
    final checked = attempts.where((attempt) => attempt.checkedByAi).length;
    final compared = attempts.where((attempt) => attempt.checkedBySelf).length;
    final saved = attempts.length - checked;
    final steps = _session.nextChoices.toList();
    return [
      const SizedBox(height: 24),
      _inset(
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ExcludeSemantics(
            child: MaterialGlyph(
              shape: materialShapeFor(_session),
              size: 72,
              progress: loopProgressFor(_session),
            ),
          ),
        ),
      ),
      const SizedBox(height: 28),
      _inset(
        Semantics(
          header: true,
          child: Text(
            l10n.stageComplete,
            style: VuseType.verdict.copyWith(
              fontSize: 36,
              height: 1.12,
              color: VuseColors.onSurface,
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      _inset(
        Text(
          l10n.completeAnswers(attempts.length),
          style: VuseType.contentRow.copyWith(color: VuseColors.onSurface),
        ),
      ),
      const SizedBox(height: 12),
      for (final (count, icon, text) in [
        (checked, Icons.fact_check_outlined, l10n.completeChecked(checked)),
        (saved, Icons.bookmark_added_outlined, l10n.completeSaved(saved)),
        (compared, Icons.edit_note, l10n.completeCompared(compared)),
      ])
        if (count > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _inset(_MetaLine(icon: icon, text: text)),
          ),
      const SizedBox(height: 16),
      _inset(
        Text(
          l10n.completeBody,
          style: Theme.of(context).textTheme.bodyMedium!
              .copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      if (steps.isNotEmpty) ...[
        const SizedBox(height: 28),
        _inset(
          Semantics(
            header: true,
            child: SectionLabel(l10n.completeAnotherStep),
          ),
        ),
        const SizedBox(height: 4),
        for (final stage in steps)
          _quietAction(
            key: Key('complete-${stage.name}'),
            icon: nextStepIcon(stage),
            label: nextStepLabel(l10n, stage),
            onPressed: _busy ? null : () => _chooseStep(stage),
          ),
      ],
    ];
  }

  List<Widget> _feedbackView(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final attempt = _session.attempts.last;
    final value = attempt.feedback ?? _session.feedback!;
    final answer = attempt.text;
    final claims = _claimsOf(value, answer);
    final passages = sourcePassages(_session.source);
    final stayed = _whatStayed(context);
    final counts = <FindingKind, int>{
      for (final kind in FindingKind.values)
        kind: claims.where((claim) => claim.kind == kind).length,
    };
    final open = [
      for (final kind in [FindingKind.revisit, FindingKind.unverified])
        ...claims.where((claim) => claim.kind == kind),
    ];
    final matches = claims
        .where((claim) => claim.kind == FindingKind.matches)
        .toList();
    Widget card(_Claim claim) => _ClaimCard(
      claim: claim,
      passage: _passageOf(_session.source, passages, claim.evidence),
      onShowSource: claim.evidence.isEmpty
          ? null
          : () => _openSource(highlight: claim.evidence),
      dispute: attempt.disputeFor(claim.index),
      onDispute: _busy ? null : () => _dispute(claim),
    );
    final purpose = (value['followUp'] as Map?)?['purpose'];
    return [
      const SizedBox(height: 8),
      _StatusRow(
        leading: Icon(
          Icons.fact_check_outlined,
          size: 20,
          color: VuseColors.primary,
        ),
        label: TextSpan(text: l10n.designFeedbackChecked),
        detail: passages.length > 1
            ? l10n.designSourcePassages(passages.length)
            : null,
        onTap: () => _openSource(),
      ),
      const SizedBox(height: 28),
      if (stayed.isNotEmpty) ...[...stayed, const SizedBox(height: 32)],
      _inset(_Verdict(value['summary'] as String? ?? '')),
      const SizedBox(height: 28),
      if (claims.isNotEmpty) ...[
        _inset(DistributionBar(counts: counts)),
        const SizedBox(height: 32),
      ],
      _inset(
        Text(
          l10n.designFeedbackAnswerClaims(claims.length),
          style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 12),
      _inset(_MarkedAnswer(text: answer, claims: claims)),
      for (final claim in open) ...[const SizedBox(height: 28), card(claim)],
      if (matches.isNotEmpty) ...[
        const SizedBox(height: 28),
        Semantics(
          expanded: _matchesOpen,
          child: ProvenanceRow(
            leading: const ExcludeSemantics(
              child: KindMark(FindingKind.matches, size: 18),
            ),
            label: TextSpan(text: l10n.designFeedbackMatches(matches.length)),
            expanded: _matchesOpen,
            onTap: () => setState(() => _matchesOpen = !_matchesOpen),
          ),
        ),
        if (_matchesOpen)
          for (final claim in matches) ...[
            const SizedBox(height: 20),
            card(claim),
          ],
      ],
      if (claims.isNotEmpty) ...[
        const SizedBox(height: 20),
        _inset(_MetaLine(icon: Icons.lock_outline, text: l10n.disputePrivate)),
      ],
      if (_session.attempts.last.kind == AttemptKind.explanation &&
          purpose is String &&
          purpose.isNotEmpty) ...[
        const SizedBox(height: 32),
        _inset(
          Semantics(header: true, child: SectionLabel(l10n.nextThinkThrough)),
        ),
        const SizedBox(height: 8),
        _inset(
          Text(
            purpose,
            style: VuseType.contentRow.copyWith(color: VuseColors.onSurface),
          ),
        ),
      ],
      const SizedBox(height: 28),
      ..._comparison(context, _session.attempts.last),
      const SizedBox(height: 16),
      _inset(
        Text(
          l10n.alignmentNote,
          style: text.bodySmall!.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
    ];
  }

  List<Widget> _waitingView(BuildContext context) {
    final l10n = context.l10n;
    final date = shortDate(context, _session.reviewAt!);
    return [
      const SizedBox(height: 24),
      _inset(
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ExcludeSemantics(
            child: MaterialGlyph(
              shape: materialShapeFor(_session),
              size: 72,
              progress: loopProgressFor(_session),
            ),
          ),
        ),
      ),
      const SizedBox(height: 28),
      _inset(
        Semantics(
          header: true,
          child: Text(
            l10n.reviewWaitHeadline,
            style: VuseType.verdict.copyWith(
              fontSize: 36,
              height: 1.12,
              color: VuseColors.onSurface,
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      _inset(ContentSentence(sentenceParts(l10n.reviewWaitNotice(date), date))),
      const SizedBox(height: 20),
      _inset(
        Text(
          l10n.reviewWaitBody,
          style: Theme.of(context).textTheme.bodyMedium!
              .copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 16),
      _quietAction(
        key: const Key('change-date'),
        icon: Icons.edit_calendar_outlined,
        label: l10n.sessionChangeDate,
        onPressed: _busy ? null : _revisitLater,
      ),
      _quietAction(
        key: const Key('stop-revisiting'),
        icon: Icons.event_busy_outlined,
        label: l10n.sessionStopRevisiting,
        onPressed: _busy ? null : _stopRevisiting,
      ),
    ];
  }

  Future<void> _editPending() async {
    if (_busy) return;
    _answer.tail = null;
    setState(() {
      _session = _session.editPending(DateTime.now());
      _answer.text = _session.draft;
      _error = null;
    });
    await _flush();
  }

  Future<void> _history() async {
    if (_answering) {
      _session = _session.saveDraft(
        _session.draft,
        DateTime.now(),
        helpUsed: true,
      );
      await _flush();
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: .8,
        minChildSize: .4,
        maxChildSize: .95,
        expand: false,
        builder: (context, controller) => _Page(
          controller: controller,
          children: [
            _inset(
              Semantics(
                header: true,
                child: Text(
                  context.l10n.attemptsTitle,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (_session.attempts.isEmpty)
              _inset(
                Text(
                  context.l10n.attemptsEmpty,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: VuseColors.onSurfaceVariant),
                ),
              ),
            for (final attempt in _session.attempts.reversed) ...[
              _AttemptTile(attempt: attempt),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _inset(Widget child) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: _textInset),
  child: child,
);

List<Map> _findingsOf(Map? feedback) =>
    (feedback?['findings'] as List?)?.whereType<Map>().toList() ?? const [];

class _Claim {
  _Claim({
    required this.finding,
    required this.start,
    required this.number,
    required this.index,
  });

  final Map finding;
  final int start;
  final int number;
  final int index;

  FindingKind get kind => findingKindFor(finding['kind']);
  String get quote => finding['answerQuote'] as String? ?? '';
  String get explanation => finding['explanation'] as String? ?? '';
  String get evidence => finding['evidenceQuote'] as String? ?? '';
  int get end => start + quote.length;
}

List<_Claim> _claimsOf(Map? feedback, String answer) {
  final raw = feedback?['findings'];
  final findings = <(int, Map)>[
    if (raw is List)
      for (var i = 0; i < raw.length; i++)
        if (raw[i] is Map) (i, raw[i] as Map),
  ];
  final used = <int>{};
  final placed = <({Map finding, int start, int index})>[];
  for (final (index, finding) in findings) {
    final quote = finding['answerQuote'] is String
        ? finding['answerQuote'] as String
        : '';
    var start = -1;
    if (quote.isNotEmpty) {
      var from = 0;
      while (from <= answer.length) {
        final at = answer.indexOf(quote, from);
        if (at < 0) break;
        if (!used.contains(at)) {
          start = at;
          break;
        }
        from = at + 1;
      }
      if (start < 0) start = answer.indexOf(quote);
    }
    if (start >= 0) used.add(start);
    placed.add((finding: finding, start: start, index: index));
  }
  final order = [...placed]
    ..sort((a, b) {
      if (a.start < 0 || b.start < 0) {
        return (a.start < 0 ? 1 : 0) - (b.start < 0 ? 1 : 0);
      }
      return a.start.compareTo(b.start);
    });
  return [
    for (var i = 0; i < order.length; i++)
      _Claim(
        finding: order[i].finding,
        start: order[i].start,
        number: i + 1,
        index: order[i].index,
      ),
  ];
}

int? _passageOf(String source, List<TextRange> passages, String evidence) {
  if (passages.length < 2 || evidence.isEmpty) return null;
  final at = source.indexOf(evidence);
  if (at < 0) return null;
  var number = 0;
  for (var i = 0; i < passages.length; i++) {
    if (passages[i].start <= at) number = i + 1;
  }
  return number == 0 ? null : number;
}

class _Page extends StatelessWidget {
  const _Page({required this.controller, required this.children});

  final ScrollController controller;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.containerMargin,
          0,
          VuseSpace.containerMargin,
          32,
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: children,
      ),
    ),
  );
}

class _AnswerController extends TextEditingController {
  _AnswerController({super.text});

  int? tail;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final at = tail;
    if (at == null || at <= 0 || at >= text.length) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final muted = (style?.color ?? VuseColors.onSurface).withValues(
      alpha: 0.45,
    );
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: text.substring(at),
          style: TextStyle(
            color: muted,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.dotted,
            decorationColor: muted,
            decorationThickness: 2,
          ),
        ),
      ],
    );
  }
}

class _ListeningHeader extends StatefulWidget {
  const _ListeningHeader({required this.since});

  final DateTime since;

  @override
  State<_ListeningHeader> createState() => _ListeningHeaderState();
}

class _ListeningHeaderState extends State<_ListeningHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse
        ..stop()
        ..value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final since = widget.since;
    final seconds = math.max(0, DateTime.now().difference(since).inSeconds);
    final minutes = seconds ~/ 60;
    final elapsed = minutes >= 60
        ? '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}'
        : '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
    return MergeSemantics(
      child: Row(
        children: [
          ExcludeSemantics(
            child: FadeTransition(
              opacity: _pulse.drive(Tween(begin: 0.35, end: 1.0)),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: VuseAccents.of(context).recording,
                  shape: const CircleBorder(),
                ),
                child: const SizedBox.square(dimension: 11),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            elapsed,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontFamily: VuseType.sans,
              fontSize: 17,
              fontWeight: FontWeight.w500,
              height: 1.3,
              color: VuseColors.onSurface,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelMeter extends StatelessWidget {
  const _LevelMeter({required this.levels});

  final List<double> levels;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: context.l10n.designSessionLevel,
    value: '${(levels.last * 100).round()}%',
    child: SizedBox(
      height: 40,
      width: double.infinity,
      child: CustomPaint(
        painter: _LevelPainter(
          List.of(levels),
          Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    ),
  );
}

class _LevelPainter extends CustomPainter {
  _LevelPainter(this.levels, this.rtl);

  final List<double> levels;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    const bar = 4.0;
    const gap = 5.0;
    const minHeight = 4.0;
    final count = ((size.width + gap) / (bar + gap)).floor();
    for (var i = 0; i < count; i++) {
      final index = levels.length - count + i;
      if (index < 0) continue;
      final level = levels[index].clamp(0.0, 1.0);
      final height = math.max(minHeight, size.height * level);
      final slot = rtl ? count - 1 - i : i;
      final x = slot * (bar + gap);
      final recent = i >= count - 6;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x + bar / 2, size.height / 2),
            width: bar,
            height: height,
          ),
          const Radius.circular(bar / 2),
        ),
        Paint()
          ..color = VuseColors.primary.withValues(alpha: recent ? 1 : 0.62),
      );
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) => true;
}

class _Speaker extends StatelessWidget {
  const _Speaker({required this.label, this.mark});

  final InlineSpan label;
  final Widget? mark;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Row(
      children: [
        SizedBox.square(
          dimension: 18,
          child: Center(
            child:
                mark ??
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: VuseColors.primary.withValues(alpha: 0.18),
                  ),
                  child: SizedBox.square(
                    dimension: 18,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: VuseColors.primary,
                        ),
                        child: SizedBox.square(dimension: 8),
                      ),
                    ),
                  ),
                ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            label,
            style: Theme.of(context).textTheme.titleSmall!
                .copyWith(color: VuseColors.primary),
          ),
        ),
      ],
    ),
  );
}

final _sentenceBreak = RegExp(r'(?<=[.!?…])\s+(?=\S)|(?<=[。！？])(?=\S)');

class _Prompt extends StatelessWidget {
  const _Prompt(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final breaks = _sentenceBreak.allMatches(text.trimRight()).toList();
    final style = VuseType.content.copyWith(
      fontSize: text.length > 220 ? 21 : (text.length > 140 ? 23 : 26),
      height: 1.3,
      letterSpacing: -0.3,
      color: VuseColors.onSurface,
    );
    if (breaks.isEmpty) return Text(text, style: style);
    final split = breaks.last;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(
            text: text.substring(0, split.start),
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: VuseColors.onSurfaceVariant,
            ),
          ),
          TextSpan(text: text.substring(split.start)),
        ],
      ),
    );
  }
}

class _YouWroteEntry extends StatelessWidget {
  const _YouWroteEntry({required this.kind, required this.quote});

  final FindingKind kind;
  final String quote;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = FindingKinds.from(context).of(kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Speaker(
          mark: ExcludeSemantics(child: KindMark(kind, size: 13)),
          label: TextSpan(
            children: [
              TextSpan(
                text: '${l10n.youWrote} · ',
                style: TextStyle(color: VuseColors.onSurfaceVariant),
              ),
              TextSpan(
                text: findingKindLabel(l10n, kind),
                style: TextStyle(color: style.color),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.quoted(quote),
          style: VuseType.content.copyWith(
            fontSize: 19,
            height: 1.45,
            color: VuseColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 16, color: VuseColors.onSurfaceVariant),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
    ],
  );
}

class _ChecksLeft extends StatelessWidget {
  const _ChecksLeft({
    this.padding = EdgeInsets.zero,
    this.align = TextAlign.start,
  });

  final EdgeInsetsGeometry padding;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CheckQuota?>(
    valueListenable: checkQuota,
    builder: (context, quota, _) {
      if (quota == null || !quota.current) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: Text(
          context.l10n.checksLeft(quota.left),
          key: const Key('checks-left'),
          textAlign: align,
          style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      );
    },
  );
}

class _FirstExplanation extends StatelessWidget {
  const _FirstExplanation({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Material(
    color: VuseColors.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(VuseRadius.card),
    ),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsetsDirectional.fromSTEB(16, 2, 12, 2),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      iconColor: VuseColors.onSurfaceVariant,
      collapsedIconColor: VuseColors.onSurfaceVariant,
      title: Text(
        context.l10n.firstExplanation,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      children: [
        SelectableText(
          text,
          style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
        ),
      ],
    ),
  );
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.leading,
    required this.label,
    this.detail,
    this.onTap,
  });

  final Widget leading;
  final InlineSpan label;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: VuseColors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 12, 10),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    label,
                    style: text.titleSmall!.copyWith(
                      color: VuseColors.onSurface,
                    ),
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    detail!,
                    style: text.bodySmall!.copyWith(
                      color: VuseColors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: VuseColors.onSurfaceVariant),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final _trailingDot = RegExp(r'[.。]\s*$');

class _Verdict extends StatelessWidget {
  const _Verdict(this.summary);

  final String summary;

  static double _size(String text) => text.length <= 48
      ? 36
      : text.length <= 96
      ? 32
      : text.length <= 180
      ? 26
      : 21;

  @override
  Widget build(BuildContext context) {
    final trimmed = summary.trim();
    final breaks = _sentenceBreak.allMatches(trimmed).toList();
    final roman = VuseType.verdict.copyWith(color: VuseColors.onSurface);
    if (breaks.length == 1) {
      final first = trimmed.substring(0, breaks.first.start);
      final second = trimmed.substring(breaks.first.end);
      final lead = first.replaceFirst(_trailingDot, '');
      final main = second.replaceFirst(_trailingDot, '');
      return Semantics(
        header: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lead,
              style: VuseType.content.copyWith(
                fontSize: lead.length > 90 ? 19 : 22,
                fontStyle: FontStyle.italic,
                height: 1.3,
                color: VuseColors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              main,
              style: roman.copyWith(
                fontSize: _size(main),
                height: 1.14,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
      );
    }
    final single = breaks.isEmpty
        ? trimmed.replaceFirst(_trailingDot, '')
        : trimmed;
    return Semantics(
      header: true,
      child: Text(
        single,
        style: roman.copyWith(
          fontSize: _size(single),
          height: 1.18,
          letterSpacing: -0.4,
        ),
      ),
    );
  }
}

const _markerFollowers = '.,;:!?。，、！？';

class _MarkedAnswer extends StatelessWidget {
  const _MarkedAnswer({required this.text, required this.claims});

  final String text;
  final List<_Claim> claims;

  @override
  Widget build(BuildContext context) {
    final kinds = FindingKinds.from(context);
    final marks = <InkMark>[];
    final markers = <InlineKindMarker>[];
    for (final claim in claims) {
      if (claim.start < 0 || claim.end > text.length) continue;
      final style = kinds.of(claim.kind);
      marks.add(switch (claim.kind) {
        FindingKind.matches => InkMark(
          start: claim.start,
          end: claim.end,
          color: style.color.withValues(alpha: 0.6),
          style: InkMarkStyle.underline,
        ),
        FindingKind.revisit => InkMark(
          start: claim.start,
          end: claim.end,
          color: style.container,
          style: InkMarkStyle.band,
        ),
        FindingKind.unverified => InkMark(
          start: claim.start,
          end: claim.end,
          color: style.color,
          style: InkMarkStyle.dashedUnderline,
        ),
      });
      final follows =
          claim.end < text.length && _markerFollowers.contains(text[claim.end]);
      markers.add(
        InlineKindMarker(
          offset: follows ? claim.end + 1 : claim.end,
          kind: claim.kind,
          number: claim.number,
        ),
      );
    }
    return Semantics(
      container: true,
      label: text,
      hint: context.l10n.designFeedbackMarksHint,
      child: ExcludeSemantics(
        child: MarkedText(
          text: text,
          style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
          marks: marks,
          markers: markers,
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.color,
    required this.position,
    required this.child,
    this.padding = const EdgeInsets.all(VuseSpace.containerPadding),
  });

  final Color color;
  final int position;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    const outer = Radius.circular(VuseRadius.container);
    const inner = Radius.circular(8);
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: position == 0 ? outer : inner,
          bottom: position == 2 ? outer : inner,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _DisputeRow extends StatelessWidget {
  const _DisputeRow({
    required this.mark,
    required this.number,
    required this.onPressed,
  });

  final DisputeMark? mark;
  final int? number;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mark = this.mark;
    final action = mark == null ? l10n.disputeAction : l10n.disputeChange;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (mark != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 4),
              child: Semantics(
                liveRegion: true,
                container: true,
                child: LearnerChip(
                  l10n.disputeMarked(disputeWord(l10n, mark)),
                  key: const Key('dispute-mark'),
                ),
              ),
            ),
          TextButton.icon(
            key: const Key('dispute-control'),
            onPressed: onPressed,
            icon: const Icon(Icons.edit_note, size: 20),
            label: Text(
              action,
              semanticsLabel: number == null
                  ? null
                  : l10n.disputeActionClaim(action, number!),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({
    required this.claim,
    this.passage,
    this.onShowSource,
    this.dispute,
    this.onDispute,
  });

  final _Claim claim;
  final int? passage;
  final VoidCallback? onShowSource;
  final DisputeMark? dispute;
  final VoidCallback? onDispute;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final kind = claim.kind;
    final style = FindingKinds.from(context).of(kind);
    final label = VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant);
    final number = claim.start < 0 ? null : claim.number;
    final disputeRow = _DisputeRow(
      mark: dispute,
      number: number,
      onPressed: onDispute,
    );
    if (kind == FindingKind.unverified || claim.evidence.isEmpty) {
      return Semantics(
        container: true,
        label: number == null ? null : l10n.designFeedbackClaim(number),
        child: Material(
          color: VuseColors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VuseRadius.container),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KindLabel(kind, number: number),
                    const SizedBox(height: 12),
                    SelectableText(
                      claim.quote,
                      style: VuseType.contentRow.copyWith(
                        fontSize: 18,
                        height: 1.4,
                        color: VuseColors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      claim.explanation,
                      style: text.bodyMedium!.copyWith(
                        fontSize: 15,
                        height: 1.45,
                        color: VuseColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: disputeRow,
              ),
            ],
          ),
        ),
      );
    }
    final reasons = _sentenceBreak
        .allMatches(claim.explanation.trim())
        .toList();
    final explanation = claim.explanation.trim();
    final lead = reasons.isEmpty
        ? ''
        : explanation
              .substring(0, reasons.first.start)
              .replaceFirst(_trailingDot, '');
    final cause = reasons.isEmpty
        ? explanation
        : explanation.substring(reasons.first.end);
    return Semantics(
      container: true,
      label: number == null ? null : l10n.designFeedbackClaim(number),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: KindLabel(kind, number: number),
            ),
          ),
          _Section(
            color: VuseColors.surfaceContainerHigh,
            position: 0,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.youWrote, style: label),
                const SizedBox(height: 8),
                SelectableText(
                  l10n.quoted(claim.quote),
                  style: VuseType.pullQuote.copyWith(
                    fontSize: claim.quote.length > 160 ? 21 : 25,
                    height: 1.3,
                    letterSpacing: -0.3,
                    color: VuseColors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          _Section(
            color: Color.alphaBlend(
              style.tint(0.12),
              VuseColors.surfaceContainerHigh,
            ),
            position: 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (lead.isNotEmpty) ...[
                  Text(
                    lead,
                    style: text.titleSmall!.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: style.color,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  cause,
                  style: VuseType.content.copyWith(
                    fontSize: 17,
                    height: 1.45,
                    color: VuseColors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          _Section(
            color: VuseColors.surfaceContainer,
            position: 2,
            padding: EdgeInsetsDirectional.fromSTEB(
              16,
              onShowSource == null ? 16 : 4,
              onShowSource == null ? 16 : 4,
              16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(l10n.designFeedbackSourceSays, style: label),
                    ),
                    if (onShowSource != null)
                      TextButton(
                        onPressed: onShowSource,
                        child: Text(l10n.designFeedbackShowInSource),
                      ),
                  ],
                ),
                SizedBox(height: onShowSource == null ? 8 : 0),
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: onShowSource == null ? 0 : 12,
                  ),
                  child: SelectableText(
                    l10n.quoted(claim.evidence),
                    style: VuseType.pullQuote.copyWith(
                      fontSize: 20,
                      height: 1.4,
                      color: VuseColors.onSurface,
                    ),
                  ),
                ),
                if (passage != null) ...[
                  const SizedBox(height: 8),
                  Text(l10n.designFeedbackPassage(passage!), style: label),
                ],
              ],
            ),
          ),
          disputeRow,
        ],
      ),
    );
  }
}

class _AttemptTile extends StatelessWidget {
  const _AttemptTile({required this.attempt});

  final LearningAttempt attempt;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final claims = _claimsOf(attempt.feedback, attempt.text);
    return Material(
      color: VuseColors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VuseRadius.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: VuseColors.onSurfaceVariant,
        collapsedIconColor: VuseColors.onSurfaceVariant,
        title: Text(
          attemptLabel(l10n, attempt.kind),
          style: text.titleMedium!.copyWith(color: VuseColors.onSurface),
        ),
        subtitle: Text(
          l10n.attemptMeta(
            shortDate(context, attempt.at),
            attempt.usedHelp ? l10n.helpUsedShort : l10n.noHelpShort,
          ),
          style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
        ),
        children: [
          Text(
            attempt.prompt,
            style: VuseType.content.copyWith(
              fontSize: 17,
              height: 1.4,
              fontStyle: FontStyle.italic,
              color: VuseColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(
            attempt.text,
            style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
          ),
          for (final claim in claims) ...[
            const SizedBox(height: 18),
            KindLabel(
              claim.kind,
              number: claim.start < 0 ? null : claim.number,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.quoted(claim.quote),
              style: VuseType.content.copyWith(
                fontSize: 17,
                height: 1.4,
                color: VuseColors.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              claim.explanation,
              style: text.bodyMedium!.copyWith(
                color: VuseColors.onSurfaceVariant,
              ),
            ),
            if (claim.evidence.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.designFeedbackSourceSays,
                style: VuseType.meta.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.quoted(claim.evidence),
                style: VuseType.content.copyWith(
                  fontSize: 16,
                  height: 1.45,
                  color: VuseColors.onSurface,
                ),
              ),
            ],
            if (attempt.disputeFor(claim.index) case final mark?) ...[
              const SizedBox(height: 10),
              LearnerChip(l10n.disputeMarked(disputeWord(l10n, mark))),
            ],
          ],
        ],
      ),
    );
  }
}
