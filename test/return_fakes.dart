import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/home_widget.dart';
import 'package:vuse/data/read_aloud.dart';
import 'package:vuse/data/reminders.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

const returnSource =
    'A nil error means no error was returned. A non-nil error describes the failure, and the caller decides what to do next.';

final en = lookupAppLocalizations(const Locale('en'));

Map<String, dynamic> returnFeedback(String answer) => {
  'summary': 'This answer can be compared with the passage.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': answer,
      'explanation': 'The passage supports this observation.',
      'evidenceQuote': 'A nil error means no error was returned.',
    },
  ],
  'followUp': {
    'question': 'What does a non-nil error tell you?',
    'purpose': 'Connect the error value to the next step.',
  },
};

class AudienceChecker implements AssessmentService {
  final audiences = <String?>[];

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    audiences.add(audience);
    return returnFeedback(answer);
  }
}

class FakeReadAloud implements ReadAloud {
  final spoken = <(String, String)>[];
  int stops = 0;
  ReadAloudOutcome outcome = ReadAloudOutcome.done;
  bool hold = false;
  Completer<ReadAloudOutcome>? _pending;

  @override
  Future<ReadAloudOutcome> speak(String text, String language) {
    spoken.add((text, language));
    if (!hold) return Future.value(outcome);
    _pending = Completer<ReadAloudOutcome>();
    return _pending!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(ReadAloudOutcome.stopped);
    }
  }
}

class FakeReminders implements Reminders {
  bool allowed = false;
  bool grant = true;
  int requests = 0;
  int settingsOpened = 0;
  final scheduled = <List<ReminderItem>>[];
  final channels = <String>[];
  final publics = <String>[];

  @override
  Future<bool> permitted() async => allowed;

  @override
  Future<bool> requestPermission() async {
    requests++;
    if (grant) allowed = true;
    return grant;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<void> schedule(
    List<ReminderItem> items, {
    required String channelName,
    required String publicText,
  }) async {
    scheduled.add(items);
    channels.add(channelName);
    publics.add(publicText);
  }
}

class FakeWidget implements HomeWidget {
  final updates = <(String, String)>[];

  @override
  Future<void> update({required String title, required String line}) async {
    updates.add((title, line));
  }
}

LearningSession returnSession({
  String id = 'one',
  String title = 'Go errors',
  String? audience,
  String? basedOn,
  DateTime? now,
}) {
  final at = now ?? DateTime.now().toUtc();
  return LearningSession(
    id: id,
    title: title,
    goal: 'Explain what a nil error tells you.',
    source: returnSource,
    sourceUrl: 'https://go.dev/ref/spec',
    transferQuestion: 'What changes when the error is not nil?',
    createdAt: at,
    updatedAt: at,
    audience: audience,
    basedOn: basedOn,
  );
}

Widget returnApp(Widget home, {String language = 'en'}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  home: home,
);

class ReturnHost extends StatelessWidget {
  const ReturnHost(this.screen, {super.key});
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
