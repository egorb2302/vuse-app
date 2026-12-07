import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';

import 'memory_store.dart';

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

LearningSession explained(String id, String title, DateTime at) {
  final utc = at.toUtc();
  return LearningSession(
    id: id,
    title: title,
    goal: 'Explain the idea.',
    source: 'A short source passage.',
    transferQuestion: 'Give a new example.',
    createdAt: utc,
    updatedAt: utc,
    stage: SessionStage.awaitingFeedback,
    attempts: [
      LearningAttempt(
        kind: AttemptKind.explanation,
        text: 'Words about $title.',
        at: utc,
        usedHelp: false,
        prompt: 'Explain the idea.',
      ),
    ],
  );
}

Future<void> openHistory(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  LearningSession fresh(String id, String title, DateTime at) =>
      LearningSession(
        id: id,
        title: title,
        goal: 'Explain the idea.',
        source: 'A short source passage.',
        transferQuestion: 'Give a new example.',
        createdAt: at,
        updatedAt: at,
      );

  for (final size in [const Size(412, 915), const Size(320, 640)]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final title in ['Nil', 'Closures capture variables in a loop']) {
        testWidgets(
          'Today fits "$title" at ${size.width.toInt()} wide and $scale text',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final store = MemoryStore();
            store.sessions['hero'] = fresh(
              'hero',
              title,
              DateTime.now().toUtc(),
            );
            await tester.pumpWidget(app(VuseHome(store: store), scale: scale));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('vuse'), findsOneWidget);
            final heading = tester.getRect(find.text(title));
            final button = tester.getRect(find.text(en.continueAction));
            final brand = tester.getRect(find.text('vuse'));
            expect(brand.bottom, lessThanOrEqualTo(heading.top));
            expect(heading.bottom, lessThan(button.top));
            expect(
              (tester.getRect(find.byType(FilledButton)).center.dx -
                      size.width / 2)
                  .abs(),
              lessThan(1),
            );
          },
        );
      }
    }
  }

  testWidgets('Today swipes and dots move between materials and samples', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now().toUtc();
    final store = MemoryStore()
      ..sessions['a'] = fresh('a', 'Alpha', now)
      ..sessions['b'] = fresh(
        'b',
        'Beta',
        now.subtract(const Duration(minutes: 5)),
      );
    await tester.pumpWidget(app(VuseHome(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    await tester.fling(find.text('Alpha'), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    await tester.fling(find.text('Beta'), const Offset(300, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
  });

  testWidgets('Today exposes next and previous to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now().toUtc();
    final store = MemoryStore()
      ..sessions['a'] = fresh('a', 'Alpha', now)
      ..sessions['b'] = fresh(
        'b',
        'Beta',
        now.subtract(const Duration(minutes: 5)),
      );
    await tester.pumpWidget(app(VuseHome(store: store)));
    await tester.pumpAndSettle();
    final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
    var node = tester.getSemantics(find.bySemanticsLabel(RegExp('^Alpha')));
    expect(node.value, '1 / 5');
    owner.performAction(node.id, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    node = tester.getSemantics(find.bySemanticsLabel(RegExp('^Beta')));
    owner.performAction(node.id, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('first run shows samples with the paste link and no add FAB', (
    tester,
  ) async {
    await tester.pumpWidget(app(VuseHome(store: MemoryStore())));
    await tester.pumpAndSettle();
    expect(find.text(en.designFirstRunTry), findsOneWidget);
    expect(find.text(en.designFirstRunPaste), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('History groups entries by local day and moves between months', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final previous = DateTime(now.year, now.month - 1);
    final firstMorning = DateTime(now.year, now.month, 1, 0, 30);
    final firstNight = DateTime(now.year, now.month, 1, 23, 50);
    final lastNight = DateTime(now.year, now.month, 0, 23, 30);
    final store = MemoryStore();
    for (final session in [
      explained('alpha', 'Alpha topic', firstMorning),
      explained('gamma', 'Gamma topic', firstNight),
      explained('beta', 'Beta topic', lastNight),
    ]) {
      store.sessions[session.id] = session;
    }
    String month(DateTime value) => value.year == now.year
        ? DateFormat.MMMM('en').format(value)
        : DateFormat.yMMMM('en').format(value);
    String day(DateTime value) => DateFormat.MMMMEEEEd('en').format(value);
    Finder sentence(String title) =>
        find.text(en.designHistoryExplained(title), findRichText: true);
    Finder cell(DateTime value, int count) {
      final today = DateUtils.isSameDay(value, now);
      final name = DateFormat.MMMMd('en').format(value);
      final label = en.designHistoryDay(
        count,
        today ? '${en.navToday}, $name' : name,
      );
      return find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
      );
    }

    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );

    await tester.pumpWidget(app(VuseHome(store: store)));
    await tester.pumpAndSettle();
    await openHistory(tester, en.navHistory);
    expect(find.text(month(current)), findsOneWidget);
    expect(find.text(day(firstMorning)), findsOneWidget);
    expect(sentence('Alpha topic'), findsOneWidget);
    expect(sentence('Gamma topic'), findsOneWidget);
    expect(sentence('Beta topic'), findsNothing);
    expect(find.text(day(lastNight)), findsNothing);
    expect(cell(firstMorning, 2), findsOneWidget);
    expect(
      tester.getTopLeft(sentence('Gamma topic')).dy,
      lessThan(tester.getTopLeft(sentence('Alpha topic')).dy),
    );
    expect(button(en.designHistoryPreviousMonth).onPressed, isNotNull);
    expect(button(en.designHistoryNextMonth).onPressed, isNotNull);

    await tester.tap(find.byTooltip(en.designHistoryPreviousMonth));
    await tester.pumpAndSettle();
    expect(find.text(month(previous)), findsOneWidget);
    expect(find.text(day(lastNight)), findsOneWidget);
    expect(sentence('Beta topic'), findsOneWidget);
    expect(sentence('Alpha topic'), findsNothing);
    expect(sentence('Gamma topic'), findsNothing);
    expect(cell(lastNight, 1), findsOneWidget);
    expect(button(en.designHistoryPreviousMonth).onPressed, isNotNull);
    expect(button(en.designHistoryNextMonth).onPressed, isNotNull);

    await tester.tap(find.byTooltip(en.designHistoryNextMonth));
    await tester.pumpAndSettle();
    expect(find.text(month(current)), findsOneWidget);
    expect(sentence('Alpha topic'), findsOneWidget);
    expect(sentence('Beta topic'), findsNothing);
    expect(button(en.designHistoryNextMonth).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the month arrows work past the first entry and into the future',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final store = MemoryStore();
      final session = explained('alpha', 'Alpha topic', now);
      store.sessions[session.id] = session;
      String month(DateTime value) => value.year == now.year
          ? DateFormat.MMMM('en').format(value)
          : DateFormat.yMMMM('en').format(value);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openHistory(tester, en.navHistory);

      await tester.tap(find.byTooltip(en.designHistoryPreviousMonth));
      await tester.pumpAndSettle();
      final earlier = DateTime(now.year, now.month - 1);
      expect(find.text(month(earlier)), findsOneWidget);
      expect(
        find.text(en.designHistoryMonthEmpty(month(earlier))),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(en.designHistoryPreviousMonth));
      await tester.pumpAndSettle();
      expect(
        find.text(month(DateTime(now.year, now.month - 2))),
        findsOneWidget,
      );

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip(en.designHistoryNextMonth));
        await tester.pumpAndSettle();
      }
      final later = DateTime(now.year, now.month + 1);
      expect(find.text(month(later)), findsOneWidget);
      expect(
        find.text(en.designHistoryMonthEmpty(month(later))),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the arrows stay enabled with an empty history', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(VuseHome(store: MemoryStore())));
    await tester.pumpAndSettle();
    await openHistory(tester, en.navHistory);
    final now = DateTime.now();
    String month(DateTime value) => value.year == now.year
        ? DateFormat.MMMM('en').format(value)
        : DateFormat.yMMMM('en').format(value);
    await tester.tap(find.byTooltip(en.designHistoryNextMonth));
    await tester.pumpAndSettle();
    expect(find.text(month(DateTime(now.year, now.month + 1))), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip(en.designHistoryPreviousMonth));
      await tester.pumpAndSettle();
    }
    expect(find.text(month(DateTime(now.year, now.month - 1))), findsOneWidget);
  });

  testWidgets('History All shows a summary and every entry by month', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final recent = DateTime(now.year, now.month, 1, 12);
    final older = DateTime(now.year, now.month - 2, 10, 12);
    final oldest = DateTime(now.year - 1, 3, 5, 9);
    LearningAttempt attempt(AttemptKind kind, DateTime at, String text) =>
        LearningAttempt(
          kind: kind,
          text: text,
          at: at.toUtc(),
          usedHelp: false,
          prompt: 'Explain the idea.',
        );
    LearningSession session(String id, String title, List<LearningAttempt> a) =>
        LearningSession(
          id: id,
          title: title,
          goal: 'Explain the idea.',
          source: 'A short source passage.',
          transferQuestion: 'Give a new example.',
          createdAt: a.first.at,
          updatedAt: a.last.at,
          stage: SessionStage.awaitingFeedback,
          attempts: a,
        );
    final store = MemoryStore();
    for (final s in [
      session('one', 'First topic', [
        attempt(AttemptKind.explanation, oldest, 'Oldest words.'),
        attempt(AttemptKind.revision, older, 'Older words.'),
      ]),
      session('two', 'Second topic', [
        attempt(AttemptKind.explanation, recent, 'Recent words.'),
        attempt(
          AttemptKind.transfer,
          recent.add(const Duration(hours: 1)),
          'Applied.',
        ),
        attempt(
          AttemptKind.delayedReview,
          recent.add(const Duration(hours: 2)),
          'Again.',
        ),
      ]),
    ]) {
      store.sessions[s.id] = s;
    }
    String month(DateTime value) => value.year == now.year
        ? DateFormat.MMMM('en').format(value)
        : DateFormat.yMMMM('en').format(value);
    await tester.pumpWidget(app(VuseHome(store: store)));
    await tester.pumpAndSettle();
    await openHistory(tester, en.navHistory);
    await tester.tap(find.text(en.historyViewAll));
    await tester.pumpAndSettle();

    expect(find.byTooltip(en.designHistoryPreviousMonth), findsNothing);
    expect(find.text(en.historySummaryTitle), findsOneWidget);
    String valueOf(String label) {
      final texts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(ValueKey('summary-$label')),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .toList();
      return texts.last!;
    }

    expect(valueOf(en.historySummaryMaterials), '2');
    expect(valueOf(en.historySummaryExplanations), '2');
    expect(valueOf(en.historySummaryRevisions), '1');
    expect(valueOf(en.historySummaryTransfers), '1');
    expect(valueOf(en.historySummaryReviews), '1');
    expect(find.text(en.historySummaryFollowUps), findsNothing);
    expect(
      valueOf(en.historySummaryFirst),
      DateFormat.yMMMd('en').format(oldest),
    );
    expect(
      valueOf(en.historySummaryLast),
      DateFormat.yMMMd('en').format(recent.add(const Duration(hours: 2))),
    );

    double y(Finder f) => tester.getTopLeft(f.first).dy;
    final headers = [
      find.text(month(recent)),
      find.text(month(older)),
      find.text(month(oldest)),
    ];
    for (final header in headers) {
      expect(header, findsOneWidget);
    }
    expect(y(headers[0]), lessThan(y(headers[1])));
    expect(y(headers[1]), lessThan(y(headers[2])));
    Finder sentence(String text) => find.text(text, findRichText: true);
    expect(sentence(en.designHistoryApplied('Second topic')), findsOneWidget);
    expect(sentence(en.designHistoryRevised('First topic')), findsOneWidget);
    expect(
      y(sentence(en.designHistoryApplied('Second topic'))),
      lessThan(y(headers[1])),
    );
    expect(
      y(sentence(en.designHistoryRevised('First topic'))),
      inInclusiveRange(y(headers[1]), y(headers[2])),
    );
    expect(find.text(en.designHistoryDay(1, 'x')), findsNothing);

    await tester.tap(sentence(en.designHistoryRevised('First topic')));
    await tester.pumpAndSettle();
    expect(find.byType(VuseHome), findsNothing);
    expect(find.byType(VuseHome, skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.historyViewCalendar));
    await tester.pumpAndSettle();
    expect(find.byTooltip(en.designHistoryPreviousMonth), findsOneWidget);
  });

  testWidgets('History All with no entries shows the empty text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(VuseHome(store: MemoryStore())));
    await tester.pumpAndSettle();
    await openHistory(tester, en.navHistory);
    await tester.tap(find.text(en.historyViewAll));
    await tester.pumpAndSettle();
    expect(find.text(en.historyEmpty), findsOneWidget);
    expect(find.text(en.historySummaryTitle), findsNothing);
  });

  for (final (language, first) in [('en', 0), ('ru', 1)]) {
    testWidgets('the $language History calendar starts on its first weekday', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(VuseHome(store: MemoryStore()), language: language),
      );
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(Locale(language));
      await openHistory(tester, l10n.navHistory);
      final material = MaterialLocalizations.of(
        tester.element(find.byType(VuseHome)),
      );
      expect(material.firstDayOfWeekIndex, first);
      final narrow = material.narrowWeekdays;
      final headers = [
        for (final element
            in find
                .byWidgetPredicate(
                  (widget) => widget is Text && narrow.contains(widget.data),
                )
                .evaluate())
          (
            (element.widget as Text).data!,
            tester.getCenter(find.byElementPredicate((e) => e == element)).dx,
          ),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      expect(headers.map((header) => header.$1).toList(), [
        for (var i = 0; i < 7; i++) narrow[(first + i) % 7],
      ]);
      final now = DateTime.now();
      final column = (DateTime(now.year, now.month).weekday % 7 - first) % 7;
      final one = tester.getCenter(find.text('1')).dx;
      final nearest = [for (var i = 0; i < 7; i++) (headers[i].$2 - one).abs()];
      expect(nearest.indexOf(nearest.reduce((a, b) => a < b ? a : b)), column);
      expect(tester.takeException(), isNull);
    });
  }
}
