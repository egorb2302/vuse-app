import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/session_store.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

class SourceChecker implements AssessmentService {
  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async => {
    'summary': 'Test-only feedback for native flow verification.',
    'findings': [
      {
        'kind': 'correct',
        'answerQuote': answer,
        'explanation':
            'Native test response; this does not certify AI quality.',
        'evidenceQuote': source,
      },
    ],
    'followUp': {
      'question': 'What happens if the result is not nil?',
      'purpose': 'Verify the native next-step flow.',
    },
  };
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native SQLite draft restoration, source use, feedback, own material and export',
    (tester) async {
      var store = await SessionStore.open();
      final app = VuseApp(
        language: ValueNotifier(const Locale('en')),
        theme: vuseTheme(Brightness.dark),
        home: VuseHome(store: store, assessmentService: SourceChecker()),
      );
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read the topic'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('I’m ready to explain'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('I’m ready to explain'));
      await tester.pumpAndSettle();
      const draft = 'The function executes before the error check.';
      await tester.enterText(find.byKey(const Key('answer-field')), draft);
      await tester.tap(find.byTooltip('Save and go back'));
      await tester.pumpAndSettle();
      final saved = (await store.all()).first;
      expect(saved.draft, draft);
      await tester.pumpWidget(const SizedBox.shrink());
      await store.close();
      store = await SessionStore.open();
      expect((await store.load(saved.id))!.draft, draft);
      await tester.pumpWidget(
        VuseApp(
          language: ValueNotifier(const Locale('en')),
          theme: vuseTheme(Brightness.dark),
          home: VuseHome(store: store, assessmentService: SourceChecker()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(draft), findsOneWidget);
      await tester.tap(find.text('Read the source again'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Back to learning'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Back to learning'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check my explanation'));
      await tester.pumpAndSettle();
      expect(find.text('From your source'), findsOneWidget);
      final checked = (await store.load(saved.id))!;
      expect(checked.attempts.single.usedHelp, isTrue);
      expect(checked.attempts.single.feedback, isNotNull);
      await tester.tap(find.text('Answer a question'));
      await tester.pumpAndSettle();
      expect(
        find.text('What happens if the result is not nil?'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Save and go back'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Add your own material'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Add your own material'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Native storage check');
      await tester.enterText(
        fields.at(1),
        'What does retrieval practice ask you to do?',
      );
      await tester.enterText(
        fields.at(2),
        'Retrieval practice asks a learner to reconstruct information from memory before looking at the material.',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Start explaining'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Start explaining'));
      await tester.pumpAndSettle();
      expect(find.text('Native storage check'), findsOneWidget);
      await tester.tap(find.byTooltip('Save and go back'));
      await tester.pumpAndSettle();
      await store.saveSetting(
        'gatewayToken',
        'test-only-token-excluded-from-export',
      );
      final exported = await store.export();
      expect(exported, isNot(contains('test-only-token-excluded-from-export')));
      expect((jsonDecode(exported) as Map)['sessions'], hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
      await store.close();
    },
  );
}
