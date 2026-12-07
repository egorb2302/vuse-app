import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/search_screen.dart';
import 'package:vuse/ui/session_screen.dart';

import 'home_test.dart' show app, en;
import 'library_test.dart' show phone, storeWith, openTab;
import 'memory_store.dart';

LearningSession item(
  String id,
  String title, {
  String goal = 'Explain the idea.',
  String source = 'A short source passage.',
  String draft = '',
  String? answer,
  String? summary,
  SessionStatus status = SessionStatus.active,
  Duration age = Duration.zero,
}) {
  final at = DateTime.now().toUtc().subtract(age);
  return LearningSession(
    id: id,
    title: title,
    goal: goal,
    source: source,
    transferQuestion: 'Give a new example.',
    createdAt: at,
    updatedAt: at,
    stage: answer == null
        ? SessionStage.explaining
        : status == SessionStatus.active
        ? SessionStage.feedback
        : SessionStage.complete,
    draft: draft,
    status: status,
    attempts: [
      if (answer != null)
        LearningAttempt(
          kind: AttemptKind.explanation,
          text: answer,
          at: at,
          usedHelp: false,
          prompt: goal,
          feedback: summary == null
              ? null
              : {'summary': summary, 'findings': <Object>[]},
        ),
    ],
  );
}

List<LearningSession> library() => [
  item('t', 'Zebra crossing', age: const Duration(minutes: 1)),
  item(
    'g',
    'Goal holder',
    goal: 'Why does the quokka smile?',
    age: const Duration(minutes: 2),
  ),
  item(
    's',
    'Source holder',
    source: 'The narwhal tusk is a tooth.',
    age: const Duration(minutes: 3),
  ),
  item(
    'a',
    'Answer holder',
    answer: 'An okapi is not a zebra relative.',
    age: const Duration(minutes: 4),
  ),
  item(
    'd',
    'Draft holder',
    draft: 'The axolotl keeps its gills.',
    age: const Duration(minutes: 5),
  ),
  item(
    'm',
    'Summary holder',
    answer: 'Plain words.',
    summary: 'You covered the pangolin scales.',
    age: const Duration(minutes: 6),
  ),
  item('r', 'Привет Мир', age: const Duration(minutes: 7)),
  item(
    'x',
    'Archived holder',
    status: SessionStatus.archived,
    source: 'Shelved vicuna note.',
    answer: 'Done.',
    age: const Duration(minutes: 8),
  ),
];

Future<void> openSearch(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.search).first);
  await tester.pumpAndSettle();
}

Future<void> typeQuery(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(searchDebounce + const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

Future<void> pumpHome(
  WidgetTester tester,
  MemoryStore store, {
  double width = 412,
  double height = 915,
  double scale = 1,
  String language = 'en',
}) async {
  phone(tester, width: width, height: height);
  await tester.pumpWidget(
    app(
      VuseHome(store: store),
      scale: scale,
      language: language,
    ),
  );
  await tester.pumpAndSettle();
}

List<String> boldParts(WidgetTester tester) {
  final parts = <String>[];
  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(SearchScreen),
      matching: find.byType(RichText),
    ),
  )) {
    rich.text.visitChildren((span) {
      if (span is TextSpan &&
          span.style?.fontWeight == FontWeight.w700 &&
          span.text != null) {
        parts.add(span.text!);
      }
      return true;
    });
  }
  return parts;
}

void main() {
  test('snippets never split a surrogate pair', () {
    final hit = searchSession(
      item('e', 'Emoji', source: '😀${'b' * 29}needle${'c' * 69}😀tail'),
      'needle',
    )!;
    for (final part in [hit.before, hit.after]) {
      for (var i = 0; i < part.length; i++) {
        final unit = part.codeUnitAt(i);
        final high = unit >= 0xd800 && unit <= 0xdbff;
        final low = unit >= 0xdc00 && unit <= 0xdfff;
        if (high) {
          expect(i + 1 < part.length, isTrue, reason: part);
          final next = part.codeUnitAt(i + 1);
          expect(next >= 0xdc00 && next <= 0xdfff, isTrue, reason: part);
          i++;
        } else {
          expect(low, isFalse, reason: part);
        }
      }
    }
  });

  group('Search', () {
    testWidgets('the search button is on Today and in Library, 48dp', (
      tester,
    ) async {
      await pumpHome(tester, storeWith(library()));
      final button = find.byTooltip(en.searchTooltip);
      expect(button, findsOneWidget);
      expect(tester.getSize(button), const Size(48, 48));
      await openTab(tester, en.designNavLibrary);
      expect(button, findsOneWidget);
      await openSearch(tester);
      expect(find.byType(SearchScreen), findsOneWidget);
    });

    testWidgets('an empty query shows a calm hint and nothing else', (
      tester,
    ) async {
      await pumpHome(tester, storeWith(library()));
      await openSearch(tester);
      expect(find.text(en.searchPrompt), findsOneWidget);
      expect(find.text(en.searchNoResults), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autofocus, isTrue);
      await typeQuery(tester, '   ');
      expect(find.text(en.searchPrompt), findsOneWidget);
    });

    testWidgets('results wait for the debounce', (tester) async {
      await pumpHome(tester, storeWith(library()));
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'zebra');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(en.searchInTitle), findsNothing);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text(en.searchInTitle), findsOneWidget);
    });

    for (final (query, title, where) in [
      ('ZEBRA cross', 'Zebra crossing', 'title'),
      ('quokka', 'Goal holder', 'goal'),
      ('narwhal', 'Source holder', 'source'),
      ('okapi', 'Answer holder', 'answers'),
      ('axolotl', 'Draft holder', 'draft'),
      ('pangolin', 'Summary holder', 'summary'),
    ]) {
      testWidgets('"$query" matches the $where of one session', (tester) async {
        await pumpHome(tester, storeWith(library()), height: 1600);
        await openSearch(tester);
        await typeQuery(tester, query.toUpperCase());
        expect(find.text(title), findsOneWidget);
        final label = switch (where) {
          'title' => en.searchInTitle,
          'goal' => en.searchInGoal,
          'source' => en.searchInSource,
          'answers' => en.searchInAnswers,
          'draft' => en.searchInDraft,
          _ => en.searchInSummary,
        };
        expect(find.text(label), findsOneWidget);
      });
    }

    testWidgets('a title match wins and the answer match is still found', (
      tester,
    ) async {
      await pumpHome(tester, storeWith(library()), height: 1600);
      await openSearch(tester);
      await typeQuery(tester, 'zebra');
      expect(find.text('Zebra crossing'), findsOneWidget);
      expect(find.text('Answer holder'), findsOneWidget);
      expect(find.text(en.searchInTitle), findsOneWidget);
      expect(find.text(en.searchInAnswers), findsOneWidget);
    });

    testWidgets('Cyrillic matches regardless of case', (tester) async {
      await pumpHome(tester, storeWith(library()), height: 1600);
      await openSearch(tester);
      await typeQuery(tester, 'ПРИВЕТ мИр');
      expect(find.text('Привет Мир'), findsOneWidget);
      expect(boldParts(tester), ['Привет Мир']);
      await typeQuery(tester, 'мир');
      expect(boldParts(tester), ['Мир']);
    });

    testWidgets('the matched part is bold in a snippet around it', (
      tester,
    ) async {
      final long =
          '${'Lead in text. ' * 8}The narwhal tusk is a tooth. ${'Trailing text. ' * 10}';
      final store = storeWith([item('s', 'Source holder', source: long)]);
      await pumpHome(tester, store);
      await openSearch(tester);
      await typeQuery(tester, 'NARWHAL');
      expect(boldParts(tester), ['narwhal']);
      final snippet = tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byType(SearchScreen),
              matching: find.byType(RichText),
            ),
          )
          .map((r) => r.text.toPlainText())
          .firstWhere((t) => t.contains('narwhal'));
      expect(snippet, startsWith('…'));
      expect(snippet, endsWith('…'));
      expect(snippet, contains('The narwhal tusk is a tooth.'));
      expect(snippet.length, lessThan(130));
    });

    testWidgets('state words and the archived label show', (tester) async {
      await pumpHome(tester, storeWith(library()), height: 1600);
      await openSearch(tester);
      await typeQuery(tester, 'vicuna');
      expect(find.text('Archived holder'), findsOneWidget);
      expect(
        find.text(en.searchWhereArchived(en.searchInSource)),
        findsOneWidget,
      );
      await typeQuery(tester, 'axolotl');
      expect(find.text(en.designHomeDraftSaved), findsOneWidget);
      expect(find.textContaining('Archived'), findsNothing);
    });

    testWidgets('no match says so and clearing returns the hint', (
      tester,
    ) async {
      await pumpHome(tester, storeWith(library()));
      await openSearch(tester);
      await typeQuery(tester, 'qqqq');
      expect(find.text(en.searchNoResults), findsOneWidget);
      await tester.tap(find.byTooltip(en.searchClear));
      await tester.pumpAndSettle();
      expect(find.text(en.searchPrompt), findsOneWidget);
      expect(find.text(en.searchNoResults), findsNothing);
    });

    testWidgets('each result has one combined semantics label', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHome(tester, storeWith(library()));
      await openSearch(tester);
      await typeQuery(tester, 'okapi');
      final label = en.searchResultLabel(
        'Answer holder',
        en.searchInAnswers,
        'An okapi is not a zebra relative.',
        en.designHomeFeedbackReady,
      );
      expect(find.bySemanticsLabel(label), findsOneWidget);
      handle.dispose();
    });

    testWidgets('tapping a result closes search and opens the session', (
      tester,
    ) async {
      await pumpHome(tester, storeWith(library()), height: 1600);
      await openSearch(tester);
      await typeQuery(tester, 'axolotl');
      await tester.tap(find.text('Draft holder'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsNothing);
      expect(find.byType(SessionScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsNothing);
      expect(find.byType(SearchScreen), findsNothing);
      expect(find.byType(VuseHome), findsOneWidget);
    });

    testWidgets('Back closes search', (tester) async {
      await pumpHome(tester, storeWith(library()));
      await openSearch(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsNothing);
      expect(find.byType(VuseHome), findsOneWidget);
    });

    testWidgets('320 wide at 2.0 text has no overflow', (tester) async {
      await pumpHome(
        tester,
        storeWith(library()),
        width: 320,
        height: 640,
        scale: 2,
      );
      await openSearch(tester);
      await typeQuery(tester, 'zebra');
      expect(tester.takeException(), isNull);
      expect(find.text('Zebra crossing'), findsOneWidget);
      await tester.tap(find.text('Zebra crossing'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionScreen), findsOneWidget);
    });

    testWidgets('Arabic mirrors the screen without errors', (tester) async {
      await pumpHome(
        tester,
        storeWith(library()),
        language: 'ar',
        height: 1600,
      );
      await openSearch(tester);
      await typeQuery(tester, 'zebra');
      expect(tester.takeException(), isNull);
      final context = tester.element(find.byType(SearchScreen));
      expect(Directionality.of(context), TextDirection.rtl);
      expect(find.text('Zebra crossing'), findsOneWidget);
    });
  });
}
