import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/speech.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/components.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/session_screen.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';

class FakeSpeech implements SpeechInput {
  FakeSpeech({this.isAvailable = true});
  final bool isAvailable;
  final controller = StreamController<SpeechEvent>.broadcast();
  final started = <String>[];
  int stops = 0;
  int settings = 0;

  @override
  Future<bool> available() async => isAvailable;
  @override
  Stream<SpeechEvent> get events => controller.stream;
  @override
  Future<void> start(String language) async => started.add(language);
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> openSettings() async => settings++;

  void emit(SpeechEventType type, {String text = '', String code = ''}) =>
      controller.add(SpeechEvent(type, text: text, code: code));
}

final en = lookupAppLocalizations(const Locale('en'));

Widget app(Widget home, {String language = 'en', double scale = 1}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

String fieldText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const Key('answer-field')))
    .controller!
    .text;

bool fieldReadOnly(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const Key('answer-field'))).readOnly;

Future<void> pumpSession(
  WidgetTester tester,
  MemoryStore store,
  FakeSpeech speech, {
  String language = 'en',
  String? draft,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  var session = fixtureExplaining();
  if (draft != null) session = session.saveDraft(draft, fixtureAt(2));
  store.sessions[session.id] = session;
  await tester.pumpWidget(
    app(
      SessionScreen(initialSession: session, store: store, speechInput: speech),
      language: language,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> emit(
  WidgetTester tester,
  FakeSpeech speech,
  SpeechEventType type, {
  String text = '',
  String code = '',
}) async {
  speech.emit(type, text: text, code: code);
  await tester.pump();
}

void main() {
  testWidgets('no speech service means no voice button', (tester) async {
    await pumpSession(tester, MemoryStore(), FakeSpeech(isAvailable: false));
    expect(find.byKey(const Key('voice-start')), findsNothing);
    expect(find.text(en.readSourceAgain), findsOneWidget);
  });

  testWidgets('dictation streams speech into the answer and saves it', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech);
    final id = fixtureExplaining().id;
    final start = fieldText(tester);
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    expect(speech.started, ['en']);
    expect(fieldReadOnly(tester), isTrue);
    expect(find.text(en.voiceListening), findsOneWidget);
    expect(find.text(en.checkMyExplanation), findsNothing);
    expect(find.byKey(const Key('voice-done')), findsOneWidget);

    await emit(tester, speech, SpeechEventType.partial, text: 'the function');
    expect(fieldText(tester), '$start the function');
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'the function runs first.',
    );
    expect(fieldText(tester), '$start the function runs first.');
    await tester.pump(const Duration(milliseconds: 400));
    expect(store.sessions[id]!.draft, '$start the function runs first.');

    await emit(tester, speech, SpeechEventType.partial, text: 'then it');
    expect(fieldText(tester), '$start the function runs first. then it');
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pump();
    expect(speech.stops, 1);
    expect(find.text(en.voiceStopping), findsOneWidget);
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'then it checks the error.',
    );
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    final spoken = '$start the function runs first. then it checks the error.';
    expect(fieldText(tester), spoken);
    expect(store.sessions[id]!.draft, spoken);
    expect(fieldReadOnly(tester), isFalse);
    expect(find.byKey(const Key('voice-start')), findsOneWidget);
    expect(find.text(en.voiceNothingHeard), findsNothing);
    expect(find.byType(Notice), findsNothing);
  });

  testWidgets('silence without speech leaves a hint and the text unchanged', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech);
    final start = fieldText(tester);
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.listening);
    await emit(tester, speech, SpeechEventType.stopped);
    expect(find.text(en.voiceNothingHeard), findsOneWidget);
    expect(fieldText(tester), start);
    expect(fieldReadOnly(tester), isFalse);
  });

  testWidgets('a blocked microphone offers the system settings', (
    tester,
  ) async {
    final speech = FakeSpeech();
    await pumpSession(tester, MemoryStore(), speech);
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(
      tester,
      speech,
      SpeechEventType.error,
      code: 'permission_blocked',
    );
    expect(find.text(en.voicePermissionBlocked), findsOneWidget);
    await tester.tap(find.text(en.voiceOpenSettings));
    await tester.pump();
    expect(speech.settings, 1);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.error, code: 'permission');
    expect(find.text(en.voicePermission), findsOneWidget);
    expect(find.text(en.voiceOpenSettings), findsNothing);
  });

  testWidgets('each recognizer problem gets its own message', (tester) async {
    final speech = FakeSpeech();
    await pumpSession(tester, MemoryStore(), speech);
    for (final (code, message) in [
      ('network', en.voiceNetwork),
      ('language', en.voiceLanguage),
      ('language_pending', en.voiceLanguagePending),
      ('busy', en.voiceBusy),
      ('unexpected', en.voiceFailed),
    ]) {
      await tester.tap(find.byKey(const Key('voice-start')));
      await tester.pump();
      await emit(tester, speech, SpeechEventType.error, code: code);
      expect(find.text(message), findsOneWidget, reason: code);
      expect(find.text(en.voiceOpenSettings), findsNothing, reason: code);
      expect(fieldReadOnly(tester), isFalse, reason: code);
    }
  });

  testWidgets('a network failure keeps and saves what was already heard', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, draft: '');
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'gravity pulls');
    await emit(tester, speech, SpeechEventType.error, code: 'network');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.voiceNetwork), findsOneWidget);
    expect(fieldText(tester), 'gravity pulls');
    expect(store.sessions[fixtureExplaining().id]!.draft, 'gravity pulls');
  });

  testWidgets('dictation stops at the answer limit', (tester) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, draft: 'x' * (answerLimit - 10));
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.result, text: 'y' * 40);
    await tester.pump(const Duration(milliseconds: 400));
    expect(fieldText(tester).length, answerLimit);
    expect(speech.stops, 1);
    expect(find.text(en.voiceLimit), findsOneWidget);
    expect(store.sessions[fixtureExplaining().id]!.draft.length, answerLimit);
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump();
    expect(find.text(en.voiceLimit), findsOneWidget);
    expect(fieldReadOnly(tester), isFalse);
  });

  testWidgets('leaving or backgrounding stops dictation and keeps the words', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore();
    final speech = FakeSpeech();
    final session = fixtureExplaining();
    store.sessions[session.id] = session;
    await tester.pumpWidget(app(VuseHome(store: store, speechInput: speech)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.continueAction));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'spoken words');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(speech.stops, 1);
    expect(store.sessions[session.id]!.draft, endsWith('spoken words'));
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'spoken words, corrected.',
    );
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      store.sessions[session.id]!.draft,
      endsWith('spoken words, corrected.'),
    );
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(fieldReadOnly(tester), isFalse);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'and more');
    await tester.tap(find.byTooltip(en.saveAndGoBack));
    await tester.pump();
    expect(speech.stops, 2);
    expect(find.byType(SessionScreen), findsOneWidget);
    await emit(tester, speech, SpeechEventType.result, text: 'and more words.');
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(
      store.sessions[session.id]!.draft,
      endsWith('spoken words, corrected. and more words.'),
    );
  });

  testWidgets('back still leaves if the speech service never answers', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    final session = fixtureExplaining();
    store.sessions[session.id] = session;
    await tester.pumpWidget(app(VuseHome(store: store, speechInput: speech)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.continueAction));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'unfinished');
    await tester.tap(find.byTooltip(en.saveAndGoBack));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(store.sessions[session.id]!.draft, endsWith('unfinished'));
  });

  testWidgets('Chinese dictation joins sentences without spaces', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, language: 'zh', draft: '');
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.result, text: '引力拉着卫星。');
    await emit(tester, speech, SpeechEventType.result, text: '卫星有横向速度。');
    expect(fieldText(tester), '引力拉着卫星。卫星有横向速度。');
  });

  testWidgets('Japanese dictation joins sentences without spaces', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, language: 'ja', draft: '');
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.result, text: '重力が衛星を引く。');
    await emit(tester, speech, SpeechEventType.result, text: '衛星は横に動く。');
    expect(fieldText(tester), '重力が衛星を引く。衛星は横に動く。');
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('a second system Back while dictation finishes leaves once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore();
    final speech = FakeSpeech();
    final session = fixtureExplaining();
    store.sessions[session.id] = session;
    await tester.pumpWidget(app(VuseHome(store: store, speechInput: speech)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.continueAction));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'unfinished');
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(speech.stops, 1);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(SessionScreen), findsOneWidget);
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'unfinished words.',
    );
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(find.byType(VuseHome), findsOneWidget);
    expect(store.sessions[session.id]!.draft, endsWith('unfinished words.'));
  });

  testWidgets(
    'an error while leaving still leaves and late words are ignored',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemoryStore();
      final speech = FakeSpeech();
      final session = fixtureExplaining();
      store.sessions[session.id] = session;
      await tester.pumpWidget(app(VuseHome(store: store, speechInput: speech)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.continueAction));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-start')));
      await tester.pump();
      await emit(tester, speech, SpeechEventType.partial, text: 'unfinished');
      await tester.tap(find.byTooltip(en.saveAndGoBack));
      await tester.pump();
      await emit(tester, speech, SpeechEventType.error, code: 'network');
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsNothing);
      expect(store.sessions[session.id]!.draft, endsWith('unfinished'));
      await emit(tester, speech, SpeechEventType.result, text: 'late words.');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(store.sessions[session.id]!.draft, endsWith('unfinished'));
    },
  );

  testWidgets('words on screen or a manual stop are not reported as silence', (
    tester,
  ) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, draft: '');
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'gravity pulls');
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.voiceNothingHeard), findsNothing);
    expect(fieldText(tester), 'gravity pulls');
    expect(store.sessions[fixtureExplaining().id]!.draft, 'gravity pulls');

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    expect(find.text(en.voiceNothingHeard), findsNothing);
    expect(fieldText(tester), 'gravity pulls');
    expect(fieldReadOnly(tester), isFalse);
  });

  testWidgets('a final result after stopping is saved at once', (tester) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, draft: '');
    final id = fixtureExplaining().id;
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'spoken words');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(store.sessions[id]!.draft, 'spoken words');
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'spoken words, corrected.',
    );
    expect(store.sessions[id]!.draft, 'spoken words, corrected.');
    await emit(tester, speech, SpeechEventType.stopped);
    expect(store.sessions[id]!.draft, 'spoken words, corrected.');
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(fieldReadOnly(tester), isFalse);
  });

  testWidgets('a voice notice goes away once the learner types', (
    tester,
  ) async {
    final speech = FakeSpeech();
    await pumpSession(tester, MemoryStore(), speech);
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    expect(find.text(en.voiceNothingHeard), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'typed answer',
    );
    await tester.pump();
    expect(find.text(en.voiceNothingHeard), findsNothing);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(
      tester,
      speech,
      SpeechEventType.error,
      code: 'permission_blocked',
    );
    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'typed answer again',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.voicePermissionBlocked), findsOneWidget);
    expect(find.text(en.voiceOpenSettings), findsOneWidget);
  });

  testWidgets('microphone levels show while listening and stop after finish', (
    tester,
  ) async {
    final speech = FakeSpeech();
    await pumpSession(tester, MemoryStore(), speech);
    Finder meter() => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == en.designSessionLevel,
    );
    Future<String?> level(Map<String, Object?> event) async {
      speech.controller.add(parseSpeechEvent(event));
      await tester.pump();
      if (meter().evaluate().isEmpty) return null;
      return tester.widget<Semantics>(meter()).properties.value;
    }

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    expect(meter(), findsNothing);
    for (final (rms, shown) in <(Object?, String)>[
      (4.0, '50%'),
      (10, '100%'),
      (-2, '0%'),
      (double.nan, '0%'),
      (double.infinity, '100%'),
      (double.negativeInfinity, '0%'),
      ('loud', '0%'),
      (null, '0%'),
      (25, '100%'),
      (1, '25%'),
    ]) {
      expect(
        await level({'type': 'level', 'rms': ?rms}),
        shown,
        reason: '$rms',
      );
    }
    expect(tester.takeException(), isNull);
    await emit(tester, speech, SpeechEventType.stopped);
    expect(meter(), findsNothing);
    expect(await level({'type': 'level', 'rms': 8}), isNull);
    expect(fieldReadOnly(tester), isFalse);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    expect(meter(), findsNothing);
    expect(await level({'type': 'level', 'rms': 1}), '25%');
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    expect(await level({'type': 'level', 'rms': 10}), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Done keeps the words and marks them as heard', (tester) async {
    final store = MemoryStore();
    final speech = FakeSpeech();
    await pumpSession(tester, store, speech, draft: '');
    final id = fixtureExplaining().id;
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('voice-done')),
        matching: find.text(en.designSessionDone),
      ),
      findsOneWidget,
    );
    expect(find.text(en.designSessionHeard), findsNothing);
    await emit(tester, speech, SpeechEventType.partial, text: 'gravity pulls');
    await tester.tap(find.byKey(const Key('voice-done')));
    await tester.pump();
    expect(speech.stops, 1);
    expect(find.text(en.voiceStopping), findsOneWidget);
    await emit(
      tester,
      speech,
      SpeechEventType.result,
      text: 'gravity pulls the moon.',
    );
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    expect(fieldText(tester), 'gravity pulls the moon.');
    expect(store.sessions[id]!.draft, 'gravity pulls the moon.');
    expect(fieldReadOnly(tester), isFalse);
    expect(find.text(en.designSessionHeard), findsOneWidget);
    expect(find.byType(Notice), findsNothing);

    await tester.enterText(
      find.byKey(const Key('answer-field')),
      'gravity pulls the moon, edited.',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.designSessionHeard), findsNothing);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.partial, text: 'and more');
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    expect(fieldText(tester), endsWith('and more'));
    expect(find.text(en.designSessionHeard), findsNothing);

    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('voice-done')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.designSessionHeard), findsNothing);
    expect(find.text(en.voiceNothingHeard), findsNothing);
  });

  testWidgets(
    'a voice notice with large text and the keyboard open keeps the answer visible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final speech = FakeSpeech();
      final session = fixtureExplaining();
      final store = MemoryStore()..sessions[session.id] = session;
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: session,
            store: store,
            speechInput: speech,
          ),
          scale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      tester
          .widget<OutlinedButton>(find.byKey(const Key('voice-start')))
          .onPressed!();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(en.voiceListening), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const Key('voice-done'))).bottom,
        lessThanOrEqualTo(640),
      );
      await emit(
        tester,
        speech,
        SpeechEventType.error,
        code: 'permission_blocked',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('answer-field')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.showKeyboard(find.byKey(const Key('answer-field')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final field = tester.getRect(find.byKey(const Key('answer-field')));
      final top = tester.getRect(find.byType(AppBar)).bottom;
      final notice = tester.getRect(
        find.ancestor(
          of: find.byType(Notice),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final row = tester.getRect(find.byKey(const Key('voice-row')));
      expect(notice.bottom, lessThanOrEqualTo(row.top));
      expect(row.bottom, lessThanOrEqualTo(640 - 280));
      expect(
        math.min(field.bottom, notice.top) - math.max(field.top, top),
        greaterThan(40),
      );
      expect(find.text(en.voicePermissionBlocked), findsOneWidget);
      await tester.ensureVisible(find.text(en.voiceOpenSettings));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.voiceOpenSettings));
      await tester.pump();
      expect(speech.settings, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('screen readers keep focus, hear the disclosure and results', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final speech = FakeSpeech();
    await pumpSession(tester, MemoryStore(), speech);
    final start = tester.getSemantics(find.byKey(const Key('voice-start')));
    expect(
      start,
      isSemantics(
        label: en.voiceStart,
        hint: en.voicePrivacy,
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    final source = tester.getSemantics(find.text(en.readSourceAgain));
    expect(source.id, isNot(start.id));
    expect(source.label, en.readSourceAgain);
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    final stop = tester.getSemantics(find.byKey(const Key('voice-stop')));
    expect(stop.id, start.id);
    expect(
      stop,
      isSemantics(
        label: en.voiceStop,
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pump();
    expect(
      tester.getSemantics(find.byKey(const Key('voice-stop'))),
      isSemantics(
        label: en.voiceStopping,
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    await emit(tester, speech, SpeechEventType.stopped);
    expect(
      tester.getSemantics(find.byKey(const Key('voice-start'))).id,
      start.id,
    );
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(tester, speech, SpeechEventType.stopped);
    final notice = tester.getSemantics(find.text(en.voiceNothingHeard));
    expect(notice, isSemantics(isLiveRegion: true));
    await tester.tap(find.byKey(const Key('voice-start')));
    await tester.pump();
    await emit(
      tester,
      speech,
      SpeechEventType.error,
      code: 'permission_blocked',
    );
    final blocked = tester.getSemantics(find.text(en.voicePermissionBlocked));
    final settings = tester.getSemantics(find.text(en.voiceOpenSettings));
    expect(blocked, isSemantics(isLiveRegion: true));
    expect(settings, isSemantics(isButton: true, hasTapAction: true));
    expect(settings.id, isNot(blocked.id));
    handle.dispose();
  });

  for (final language in ['de', 'ru', 'ar', 'hi']) {
    testWidgets('$language dictation uses the app language on a small screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final speech = FakeSpeech();
      final session = fixtureExplaining();
      final store = MemoryStore()..sessions[session.id] = session;
      await tester.pumpWidget(
        app(
          SessionScreen(
            initialSession: session,
            store: store,
            speechInput: speech,
          ),
          language: language,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(Locale(language));
      await tester.scrollUntilVisible(
        find.byKey(const Key('voice-start')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      tester
          .widget<OutlinedButton>(find.byKey(const Key('voice-start')))
          .onPressed!();
      await tester.pump();
      expect(speech.started, [language]);
      expect(find.text(l10n.voiceListening), findsOneWidget);
      await emit(tester, speech, SpeechEventType.error, code: 'language');
      expect(find.text(l10n.voiceLanguage), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  test('the device channel sends speech locales and parses events', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dev.vuse.vuse/speech');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await const DeviceSpeechInput().available(), isFalse);
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'available' ? true : null;
    });
    expect(await const DeviceSpeechInput().available(), isTrue);
    await const DeviceSpeechInput().start('ru');
    await const DeviceSpeechInput().start('zh');
    await const DeviceSpeechInput().start('xx');
    await const DeviceSpeechInput().stop();
    await const DeviceSpeechInput().openSettings();
    expect(calls.map((call) => call.method), [
      'available',
      'start',
      'start',
      'start',
      'stop',
      'settings',
    ]);
    expect(calls[1].arguments, {'language': 'ru-RU'});
    expect(calls[2].arguments, {'language': 'zh-CN'});
    expect(calls[3].arguments, {'language': 'en-US'});
    expect(speechLocales.keys.toSet(), appLanguages.keys.toSet());

    expect(parseSpeechEvent({'type': 'partial', 'text': 'a'}).text, 'a');
    expect(
      parseSpeechEvent({'type': 'final', 'text': 'b'}).type,
      SpeechEventType.result,
    );
    expect(parseSpeechEvent({'type': 'stopped'}).type, SpeechEventType.stopped);
    expect(
      parseSpeechEvent({'type': 'listening'}).type,
      SpeechEventType.listening,
    );
    final error = parseSpeechEvent({'type': 'error', 'code': 'network'});
    expect(error.type, SpeechEventType.error);
    expect(error.code, 'network');
    expect(parseSpeechEvent('nonsense').code, 'failed');
  });

  test('speech levels parse numbers and ignore anything else', () {
    double parsed(Map<String, Object?> event) {
      final result = parseSpeechEvent(event);
      expect(result.type, SpeechEventType.level);
      return result.level;
    }

    expect(parsed({'type': 'level', 'rms': 4.0}), 0.5);
    expect(parsed({'type': 'level', 'rms': 10}), 1.0);
    expect(parsed({'type': 'level', 'rms': 1}), 0.25);
    expect(parsed({'type': 'level', 'rms': -2}), 0.0);
    expect(parsed({'type': 'level', 'rms': -40}), 0.0);
    expect(parsed({'type': 'level', 'rms': 99}), 1.0);
    expect(parsed({'type': 'level', 'rms': double.nan}), 0.0);
    expect(parsed({'type': 'level', 'rms': double.infinity}), 1.0);
    expect(parsed({'type': 'level', 'rms': double.negativeInfinity}), 0.0);
    expect(parsed({'type': 'level', 'rms': '4'}), 0.0);
    expect(parsed({'type': 'level', 'rms': null}), 0.0);
    expect(parsed({'type': 'level'}), 0.0);
    for (final rms in [4.0, 10, double.nan, double.infinity, -3]) {
      final value = speechLevel(rms);
      expect(value.isFinite, isTrue, reason: '$rms');
      expect(value, inInclusiveRange(0.0, 1.0), reason: '$rms');
    }
  });
}
