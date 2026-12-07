import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/share_inbox.dart';
import 'package:vuse/data/topics.dart';
import 'package:vuse/data/wiki_catalog.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/components.dart';
import 'package:vuse/ui/settings_screen.dart';

import 'backup_fixtures.dart';
import 'home_test.dart' show app, en;
import 'memory_store.dart';
import 'settings_nav.dart';

LearningSession make(
  String id,
  String title, {
  SessionStage stage = SessionStage.explaining,
  SessionStatus status = SessionStatus.active,
  Duration age = Duration.zero,
  DateTime? reviewAt,
  String draft = '',
  List<LearningAttempt>? attempts,
}) {
  final at = DateTime.now().toUtc().subtract(age);
  return LearningSession(
    id: id,
    title: title,
    goal: 'Explain the idea.',
    source: 'A short source passage.',
    transferQuestion: 'Give a new example.',
    createdAt: at,
    updatedAt: at,
    stage: stage,
    status: status,
    draft: draft,
    reviewAt: reviewAt,
    attempts:
        attempts ??
        (stage == SessionStage.explaining
            ? const []
            : [
                LearningAttempt(
                  kind: AttemptKind.explanation,
                  text: 'Words about $title.',
                  at: at,
                  usedHelp: false,
                  prompt: 'Explain the idea.',
                ),
              ]),
  );
}

MemoryStore storeWith(Iterable<LearningSession> sessions) {
  final store = MemoryStore();
  for (final session in sessions) {
    store.sessions[session.id] = session;
  }
  return store;
}

void phone(WidgetTester tester, {double width = 412, double height = 915}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Finder rich(String text) => find.text(text, findRichText: true);

class FakeInbox implements ShareInbox {
  FakeInbox([this.pending]);
  SharedText? pending;
  int takes = 0;
  final controller = StreamController<SharedText>.broadcast();

  @override
  Future<SharedText?> take() async {
    takes++;
    final value = pending;
    pending = null;
    return value;
  }

  @override
  Stream<SharedText> get incoming => controller.stream;
}

class _GoneStore extends MemoryStore {
  @override
  Future<bool> update(LearningSession session) async => false;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadWikiCatalog('en');
  });

  Future<List<String>> todayTitles(
    WidgetTester tester,
    List<String> known,
  ) async {
    final seen = <String>[];
    for (var i = 0; i < 12; i++) {
      final shown = known
          .where((t) => find.text(t).evaluate().isNotEmpty)
          .toList();
      if (shown.length != 1 || seen.contains(shown.single)) break;
      seen.add(shown.single);
      await tester.fling(find.text(shown.single), const Offset(-300, 0), 1200);
      await tester.pumpAndSettle();
    }
    return seen;
  }

  group('Today', () {
    testWidgets('the hero leads; revisits and active sessions follow', (
      tester,
    ) async {
      phone(tester);
      final store = storeWith([
        make(
          'finished-new',
          'Finished newer',
          stage: SessionStage.complete,
          status: SessionStatus.finished,
        ),
        make('hero', 'Hero topic', age: const Duration(hours: 1)),
        make('old', 'Older active', age: const Duration(hours: 5)),
        make(
          'done',
          'Done one',
          stage: SessionStage.complete,
          status: SessionStatus.finished,
          age: const Duration(hours: 2),
        ),
        make(
          'planned',
          'Planned one',
          stage: SessionStage.reviewDue,
          reviewAt: DateTime.now().toUtc().add(const Duration(days: 3)),
          age: const Duration(minutes: 30),
        ),
        make(
          'due',
          'Due one',
          stage: SessionStage.reviewDue,
          reviewAt: DateTime.now().toUtc().subtract(const Duration(days: 1)),
          age: const Duration(minutes: 20),
        ),
        make(
          'arch',
          'Archived one',
          stage: SessionStage.complete,
          status: SessionStatus.archived,
          age: const Duration(hours: 3),
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      expect(find.text(en.continueAction), findsOneWidget);
      final titles = await todayTitles(tester, [
        'Hero topic',
        'Due one',
        'Planned one',
        'Older active',
        'Finished newer',
        'Done one',
        'Archived one',
      ]);
      expect(titles, ['Hero topic', 'Due one', 'Planned one', 'Older active']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a complete or planned-review session is never the hero', (
      tester,
    ) async {
      phone(tester);
      final store = storeWith([
        make(
          'planned',
          'Planned one',
          stage: SessionStage.reviewDue,
          reviewAt: DateTime.now().toUtc().add(const Duration(days: 3)),
        ),
        make('hero', 'Hero topic', age: const Duration(days: 2)),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      expect(await todayTitles(tester, ['Hero topic', 'Planned one']), [
        'Hero topic',
        'Planned one',
      ]);
    });

    testWidgets('with sessions but none active Today offers samples', (
      tester,
    ) async {
      phone(tester);
      final store = storeWith([
        make(
          'done',
          'Done one',
          stage: SessionStage.complete,
          status: SessionStatus.finished,
        ),
        make(
          'arch',
          'Archived one',
          stage: SessionStage.complete,
          status: SessionStatus.archived,
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      final sample = preparedTopicsFor('en').first.title;
      expect(find.text(sample), findsOneWidget);
      expect(find.text(en.designFirstRunTry), findsOneWidget);
      expect(find.text(en.designFirstRunPaste), findsNothing);
      expect(find.text('Done one'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a due revisit alone leads with its revisit caption', (
      tester,
    ) async {
      phone(tester);
      final store = storeWith([
        make(
          'due',
          'Due one',
          stage: SessionStage.reviewDue,
          reviewAt: DateTime.now().toUtc().subtract(const Duration(days: 1)),
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('Due one'), findsOneWidget);
      expect(find.textContaining(en.designTodayToRevisit), findsOneWidget);
      expect(find.text(en.todayNothingOpen), findsNothing);
    });
  });

  group('Library', () {
    List<LearningSession> sessions() => [
      make('a', 'Alpha active', age: const Duration(hours: 1)),
      make(
        'p',
        'Planned review',
        stage: SessionStage.reviewDue,
        reviewAt: DateTime.now().toUtc().add(const Duration(days: 3)),
        age: const Duration(hours: 2),
      ),
      make(
        'c',
        'Complete one',
        stage: SessionStage.complete,
        status: SessionStatus.finished,
        age: const Duration(hours: 3),
      ),
      make(
        'm',
        'Midway finished',
        stage: SessionStage.revision,
        status: SessionStatus.finished,
        age: const Duration(hours: 4),
      ),
      make(
        'x',
        'Archived one',
        stage: SessionStage.complete,
        status: SessionStatus.archived,
        age: const Duration(hours: 5),
      ),
    ];

    testWidgets('rows are grouped into In progress and Finished', (
      tester,
    ) async {
      phone(tester, height: 3000);
      await tester.pumpWidget(app(VuseHome(store: storeWith(sessions()))));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      double y(String text) => tester.getTopLeft(find.text(text)).dy;
      final progress = y(en.libraryInProgress);
      final finished = y(en.libraryFinished);
      expect(progress, lessThan(y('Alpha active')));
      expect(y('Alpha active'), lessThan(y('Planned review')));
      expect(y('Planned review'), lessThan(finished));
      expect(finished, lessThan(y('Complete one')));
      expect(y('Complete one'), lessThan(y('Midway finished')));
      expect(find.text('Archived one'), findsNothing);
      expect(find.text(en.designHomeSamples), findsNothing);
      expect(find.text('Nil in Go'), findsNothing);
    });

    testWidgets('the filter chips count and narrow the list', (tester) async {
      phone(tester, height: 3000);
      await tester.pumpWidget(app(VuseHome(store: storeWith(sessions()))));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      final all = '${en.libraryFilterAll} (4)';
      final progress = '${en.libraryInProgress} (2)';
      final finished = '${en.libraryFinished} (2)';
      final archived = en.libraryArchivedGroup(1);
      expect(find.text(all), findsOneWidget);
      expect(find.text(progress), findsOneWidget);
      expect(find.text(finished), findsOneWidget);
      expect(find.text(archived), findsOneWidget);
      FilterChip chip(String label) => tester.widget<FilterChip>(
        find.ancestor(of: find.text(label), matching: find.byType(FilterChip)),
      );
      expect(chip(all).selected, isTrue);

      await tester.tap(find.text(progress));
      await tester.pumpAndSettle();
      expect(chip(progress).selected, isTrue);
      expect(find.text('Alpha active'), findsOneWidget);
      expect(find.text('Planned review'), findsOneWidget);
      expect(find.text('Complete one'), findsNothing);
      expect(find.text(en.libraryInProgress), findsNothing);

      await tester.tap(find.text(finished));
      await tester.pumpAndSettle();
      expect(find.text('Complete one'), findsOneWidget);
      expect(find.text('Midway finished'), findsOneWidget);
      expect(find.text('Alpha active'), findsNothing);

      await tester.tap(find.text(archived));
      await tester.pumpAndSettle();
      expect(find.text('Archived one'), findsOneWidget);
      expect(find.text('Complete one'), findsNothing);

      await tester.tap(find.text(all));
      await tester.pumpAndSettle();
      expect(find.text('Alpha active'), findsOneWidget);
      expect(find.text('Archived one'), findsNothing);
    });

    testWidgets('a filter with no materials says so', (tester) async {
      phone(tester, height: 1200);
      final store = storeWith([make('a', 'Only active')]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.tap(find.text('${en.libraryFinished} (0)'));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryFilterEmpty), findsOneWidget);
      expect(find.text('Only active'), findsNothing);
    });

    testWidgets('an empty library points to the catalog and Add material', (
      tester,
    ) async {
      phone(tester, height: 1200);
      await tester.pumpWidget(app(VuseHome(store: MemoryStore())));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      expect(find.text(en.libraryEmptyTitle), findsOneWidget);
      expect(find.text(en.libraryEmptyBody), findsOneWidget);
      expect(find.text(en.designHomeAddMaterial), findsOneWidget);
      await tester.tap(find.text(en.libraryBrowseCatalog));
      await tester.pumpAndSettle();
      expect(find.text('Nil in Go'), findsOneWidget);
    });

    testWidgets('the square catalog button sits left of Add material', (
      tester,
    ) async {
      phone(tester, height: 1200);
      await tester.pumpWidget(app(VuseHome(store: storeWith(sessions()))));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      final catalog = tester.getRect(find.byTooltip(en.libraryCatalog));
      final add = tester.getRect(
        find.ancestor(
          of: find.text(en.designHomeAddMaterial),
          matching: find.byType(FloatingActionButton),
        ),
      );
      expect(catalog.size, const Size(56, 56));
      expect(add.height, 56);
      expect(catalog.right + 12, add.left);
      expect(catalog.top, add.top);
      expect(add.right, lessThanOrEqualTo(412));
    });

    testWidgets('the buttons appear without the scaffold scale animation', (
      tester,
    ) async {
      phone(tester, height: 1200);
      await tester.pumpWidget(app(VuseHome(store: storeWith(sessions()))));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.designNavLibrary));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(
        scaffold.floatingActionButtonAnimator,
        FloatingActionButtonAnimator.noAnimation,
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip(en.libraryCatalog), findsOneWidget);
    });

    testWidgets('the catalog button opens the catalog and a topic starts', (
      tester,
    ) async {
      phone(tester, height: 1600);
      final store = storeWith(sessions());
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.tap(find.byTooltip(en.libraryCatalog));
      await tester.pumpAndSettle();
      expect(find.text(en.catalogSearchHint), findsOneWidget);
      final topics = preparedTopicsFor('en');
      expect(find.text(en.catalogStarter), findsWidgets);
      for (final topic in topics) {
        expect(find.text(topic.title), findsOneWidget);
      }
      await tester.tap(find.text(topics.first.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.readyToExplain));
      await tester.pumpAndSettle();
      expect(
        store.sessions.values.where((s) => s.title == topics.first.title),
        hasLength(1),
      );
    });

    testWidgets('the catalog marks started topics and filters by search', (
      tester,
    ) async {
      phone(tester, height: 1600);
      final topics = preparedTopicsFor('en');
      final started = topics.first;
      final now = DateTime.now().toUtc();
      final store = storeWith([
        LearningSession(
          id: 'started',
          title: started.title,
          goal: started.question,
          source: started.source,
          transferQuestion: started.transferQuestion,
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.tap(find.byTooltip(en.libraryCatalog));
      await tester.pumpAndSettle();
      expect(find.text(en.catalogStarted), findsOneWidget);

      final other = topics.last;
      await tester.enterText(find.byType(TextField), other.title.substring(2));
      await tester.pumpAndSettle();
      expect(find.text(other.title), findsOneWidget);
      expect(find.text(started.title), findsNothing);

      await tester.enterText(
        find.byType(TextField),
        started.category.toUpperCase(),
      );
      await tester.pumpAndSettle();
      expect(find.text(started.title), findsOneWidget);
      expect(find.text(other.title), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzzzzz');
      await tester.pumpAndSettle();
      expect(find.text(en.catalogNoMatch), findsOneWidget);
    });

    testWidgets('every state has its words', (tester) async {
      phone(tester, height: 3600);
      final now = DateTime.now().toUtc();
      final store = storeWith([
        make('saved', 'Saved row', stage: SessionStage.saved),
        make('fresh', 'Fresh row'),
        make('draft', 'Draft row', draft: 'half an answer'),
        make('fb', 'Feedback row', stage: SessionStage.feedback),
        make('pend', 'Pending row', stage: SessionStage.awaitingFeedback),
        make(
          'planned',
          'Planned row',
          stage: SessionStage.reviewDue,
          reviewAt: now.add(const Duration(days: 3)),
        ),
        make(
          'due',
          'Due row',
          stage: SessionStage.reviewDue,
          reviewAt: now.subtract(const Duration(days: 1)),
        ),
        make(
          'done',
          'Done row',
          stage: SessionStage.complete,
          status: SessionStatus.finished,
        ),
        make(
          'mid',
          'Mid row',
          stage: SessionStage.revision,
          status: SessionStatus.finished,
        ),
        make(
          'mids',
          'Mids row',
          stage: SessionStage.saved,
          status: SessionStatus.finished,
        ),
        make(
          'arch',
          'Arch row',
          stage: SessionStage.complete,
          status: SessionStatus.archived,
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      String line(String state) =>
          en.stageWithDate(state, en.designHomeDaysAgo(0));
      expect(rich(line(en.stageSaved)), findsOneWidget);
      expect(rich(line(en.designHomeNotStarted)), findsOneWidget);
      expect(rich(line(en.designHomeDraftSaved)), findsOneWidget);
      expect(rich(line(en.designHomeFeedbackReady)), findsOneWidget);
      expect(rich(line(en.stageAwaitingFeedback)), findsOneWidget);
      expect(rich(line(en.reviewReady)), findsOneWidget);
      expect(rich(line(en.stageComplete)), findsOneWidget);
      expect(find.text('Arch row'), findsNothing);
      expect(rich(line(en.stageComplete)), findsOneWidget);
      expect(rich(line(en.stateFinishedAt(en.stageRevision))), findsOneWidget);
      expect(rich(line(en.stateFinishedAt(en.stageSaved))), findsOneWidget);
      expect(
        find.textContaining('Revisit on', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text(en.libraryArchivedGroup(1)));
      await tester.pumpAndSettle();
      expect(find.text('Arch row'), findsOneWidget);
      expect(rich(line(en.stageComplete)), findsOneWidget);
      expect(find.text('Done row'), findsNothing);
    });

    for (final scale in [1.0, 2.0]) {
      for (final tab in [en.designNavLibrary]) {
        testWidgets(
          'the last $tab row clears the add button at ${scale}x text',
          (tester) async {
            phone(tester, height: 640);
            final store = storeWith([
              for (var i = 0; i < 14; i++)
                make('s$i', 'Row number $i', age: Duration(hours: i + 1)),
            ]);
            await tester.pumpWidget(app(VuseHome(store: store), scale: scale));
            await tester.pumpAndSettle();
            await openTab(tester, tab);
            await tester.fling(
              find.byType(ListView).first,
              const Offset(0, -6000),
              6000,
            );
            await tester.pumpAndSettle();
            final fab = tester.getRect(find.byType(FloatingActionButton).first);
            final rows = find.descendant(
              of: find.byType(ListView).first,
              matching: find.byType(RichText),
            );
            var lowest = double.negativeInfinity;
            for (final element in rows.evaluate()) {
              final box = element.renderObject! as RenderBox;
              final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
              if (bottom > lowest) lowest = bottom;
            }
            expect(lowest, isNot(double.negativeInfinity));
            expect(lowest, lessThanOrEqualTo(fab.top));
          },
        );
      }
    }

    testWidgets('an archived session says Archived, not Finished for now', (
      tester,
    ) async {
      phone(tester, height: 3000);
      final store = storeWith([
        make('a', 'Alpha active', age: const Duration(hours: 1)),
        make(
          'ax',
          'Archived midway',
          stage: SessionStage.revision,
          status: SessionStatus.archived,
          age: const Duration(seconds: 2),
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.tap(find.text(en.libraryArchivedGroup(1)));
      await tester.pumpAndSettle();
      String line(String state) =>
          en.stageWithDate(state, en.designHomeDaysAgo(0));
      expect(rich(line(en.stateArchivedAt(en.stageRevision))), findsOneWidget);
      expect(
        find.textContaining('Finished for now', findRichText: true),
        findsNothing,
      );
    });

    testWidgets('the overflow button deletes after a confirm', (tester) async {
      phone(tester, height: 3000);
      final store = storeWith(sessions());
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      final more = find.byTooltip(en.libraryMoreFor('Alpha active'));
      expect(tester.getSize(more), const Size(48, 48));
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryDeleteAction));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryDeleteTitle), findsOneWidget);
      expect(find.text(en.libraryDeleteBody), findsOneWidget);
      await tester.tap(find.text(en.cancel));
      await tester.pumpAndSettle();
      expect(store.sessions.containsKey('a'), isTrue);
      expect(find.text('Alpha active'), findsOneWidget);

      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryDeleteAction));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(en.libraryDeleteAction),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.sessions.containsKey('a'), isFalse);
      expect(find.text('Alpha active'), findsNothing);
      expect(find.text(en.libraryDeleted), findsOneWidget);
    });

    testWidgets('a long press opens the same delete flow', (tester) async {
      phone(tester, height: 3000);
      final store = storeWith(sessions());
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.longPress(find.text('Complete one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryDeleteAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.cancel));
      await tester.pumpAndSettle();
      expect(store.sessions.containsKey('c'), isTrue);
      await tester.longPress(find.text('Complete one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryDeleteAction));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(en.libraryDeleteAction),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.sessions.containsKey('c'), isFalse);
      expect(find.text('Complete one'), findsNothing);
      expect(find.text(en.libraryDeleted), findsOneWidget);
    });

    testWidgets('a failed delete keeps the session and says so', (
      tester,
    ) async {
      phone(tester, height: 3000);
      final store = storeWith(sessions());
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      store.failWrites = true;
      await tester.tap(find.byTooltip(en.libraryMoreFor('Alpha active')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryDeleteAction));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(en.libraryDeleteAction),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.sessions.containsKey('a'), isTrue);
      expect(find.text(en.libraryDeleteFailed), findsOneWidget);
    });

    testWidgets('320 wide at 2.0 text keeps rows and the button usable', (
      tester,
    ) async {
      phone(tester, width: 320, height: 640);
      final store = storeWith([
        make(
          'a',
          'A fairly long title about promise callbacks and timers',
          draft: 'x',
        ),
        make(
          'b',
          'Another long finished title about closures',
          stage: SessionStage.revision,
          status: SessionStatus.finished,
        ),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store), scale: 2));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      expect(tester.takeException(), isNull);
      final button = find.byType(IconButton).first;
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Arabic mirrors the row and keeps the overflow button', (
      tester,
    ) async {
      phone(tester, height: 1600);
      final store = storeWith(sessions());
      await tester.pumpWidget(app(VuseHome(store: store), language: 'ar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(NavigationDestination).at(1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final context = tester.element(find.text('Alpha active'));
      expect(Directionality.of(context), TextDirection.rtl);
      final icon = find.byIcon(Icons.more_vert).first;
      expect(
        tester.getCenter(icon).dx,
        lessThan(tester.getCenter(find.text('Alpha active')).dx),
      );
    });
  });

  group('Pin and archive', () {
    List<LearningSession> sessions() => [
      make('a', 'Alpha active', age: const Duration(hours: 1)),
      make(
        'c',
        'Complete one',
        stage: SessionStage.complete,
        status: SessionStatus.finished,
        age: const Duration(hours: 3),
      ),
      make(
        'x',
        'Archived one',
        stage: SessionStage.complete,
        status: SessionStatus.archived,
        age: const Duration(hours: 5),
      ),
    ];

    Future<void> openMore(WidgetTester tester, String title) async {
      await tester.tap(find.byTooltip(en.libraryMoreFor(title)));
      await tester.pumpAndSettle();
    }

    Future<void> library(WidgetTester tester, MemoryStore store) async {
      phone(tester, height: 3000);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
    }

    testWidgets('pin from the overflow sheet puts the session on Today', (
      tester,
    ) async {
      final store = storeWith(sessions());
      await library(tester, store);
      await openMore(tester, 'Complete one');
      expect(find.text(en.libraryUnpin), findsNothing);
      await tester.tap(find.text(en.libraryPin));
      await tester.pumpAndSettle();
      expect(store.sessions['c']!.pinned, isTrue);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      await openTab(tester, en.navToday);
      expect(find.text('Alpha active'), findsOneWidget);
      await tester.fling(
        find.text('Alpha active'),
        const Offset(-300, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(find.text('Complete one'), findsOneWidget);
      expect(find.textContaining(en.todayPinned), findsOneWidget);
    });

    testWidgets('a long press offers Unpin and unpins', (tester) async {
      final store = storeWith(sessions());
      store.sessions['c'] = store.sessions['c']!.setPinned(
        true,
        DateTime.now().toUtc(),
      );
      await library(tester, store);
      await tester.longPress(find.text('Complete one'));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryPin), findsNothing);
      await tester.tap(find.text(en.libraryUnpin));
      await tester.pumpAndSettle();
      expect(store.sessions['c']!.pinned, isFalse);
      expect(find.byIcon(Icons.push_pin), findsNothing);
      await openTab(tester, en.navToday);
      expect(find.text(en.todayPinned), findsNothing);
    });

    testWidgets('Today shows pinned sessions once, above Your materials', (
      tester,
    ) async {
      phone(tester, height: 2400);
      final now = DateTime.now().toUtc();
      final store = storeWith([
        make('hero', 'Hero topic', age: const Duration(minutes: 1)),
        make('pin', 'Pinned active', age: const Duration(hours: 2)),
        make('plain', 'Plain active', age: const Duration(hours: 3)),
        make(
          'done',
          'Pinned done',
          stage: SessionStage.complete,
          status: SessionStatus.finished,
          age: const Duration(hours: 4),
        ),
        make(
          'due',
          'Pinned due',
          stage: SessionStage.reviewDue,
          reviewAt: now.subtract(const Duration(days: 1)),
          age: const Duration(hours: 5),
        ),
      ]);
      for (final id in ['hero', 'pin', 'done', 'due']) {
        store.sessions[id] = store.sessions[id]!.setPinned(true, now);
      }
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      expect(
        await todayTitles(tester, [
          'Hero topic',
          'Pinned active',
          'Pinned done',
          'Pinned due',
          'Plain active',
        ]),
        [
          'Hero topic',
          'Pinned active',
          'Pinned done',
          'Pinned due',
          'Plain active',
        ],
      );
    });

    testWidgets('archive hides the session, says so and Undo restores it', (
      tester,
    ) async {
      final store = storeWith(sessions());
      await library(tester, store);
      await openMore(tester, 'Alpha active');
      await tester.tap(find.text(en.libraryArchive));
      await tester.pumpAndSettle();
      expect(store.sessions['a']!.status, SessionStatus.archived);
      expect(find.text(en.libraryArchivedSnack), findsOneWidget);
      expect(find.text('Alpha active'), findsNothing);
      expect(find.text(en.libraryInProgress), findsNothing);
      expect(find.text(en.libraryArchivedGroup(2)), findsOneWidget);
      await openTab(tester, en.navToday);
      expect(find.text('Alpha active'), findsNothing);
      await openTab(tester, en.designNavLibrary);
      await tester.tap(find.text(en.libraryUndo));
      await tester.pumpAndSettle();
      expect(store.sessions['a']!.status, SessionStatus.active);
      expect(find.text('Alpha active'), findsOneWidget);
      expect(find.text(en.libraryArchivedGroup(1)), findsOneWidget);
    });

    testWidgets('Undo brings a finished session back as finished', (
      tester,
    ) async {
      final store = storeWith([
        ...sessions(),
        make(
          'f',
          'Finished mid-path',
          stage: SessionStage.feedback,
          status: SessionStatus.finished,
          age: const Duration(hours: 2),
        ),
      ]);
      await library(tester, store);
      await openMore(tester, 'Finished mid-path');
      await tester.tap(find.text(en.libraryArchive));
      await tester.pumpAndSettle();
      expect(store.sessions['f']!.status, SessionStatus.archived);
      await tester.tap(find.text(en.libraryUndo));
      await tester.pumpAndSettle();
      expect(store.sessions['f']!.status, SessionStatus.finished);
      await openTab(tester, en.navToday);
      expect(find.text('Finished mid-path'), findsNothing);
    });

    testWidgets('pinning, unpinning and archiving keep the Today hero', (
      tester,
    ) async {
      final store = storeWith([
        make('hero', 'Current hero', age: const Duration(hours: 1)),
        make('b', 'Older material', age: const Duration(hours: 6)),
        make('z', 'Oldest material', age: const Duration(hours: 9)),
      ]);
      await library(tester, store);
      final before = {for (final s in store.sessions.values) s.id: s.updatedAt};
      await openMore(tester, 'Older material');
      await tester.tap(find.text(en.libraryPin));
      await tester.pumpAndSettle();
      await openMore(tester, 'Older material');
      await tester.tap(find.text(en.libraryUnpin));
      await tester.pumpAndSettle();
      await openMore(tester, 'Oldest material');
      await tester.tap(find.text(en.libraryArchive));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.libraryUndo));
      await tester.pumpAndSettle();
      for (final s in store.sessions.values) {
        expect(s.updatedAt, before[s.id], reason: s.id);
      }
      await openTab(tester, en.navToday);
      expect(find.text('Current hero'), findsOneWidget);
      expect(find.text('Older material'), findsNothing);
    });

    testWidgets('archiving a pinned session unpins it and Undo pins it again', (
      tester,
    ) async {
      final store = storeWith(sessions());
      store.sessions['a'] = store.sessions['a']!.setPinned(
        true,
        DateTime.now().toUtc(),
      );
      await library(tester, store);
      await openMore(tester, 'Alpha active');
      await tester.tap(find.text(en.libraryArchive));
      await tester.pumpAndSettle();
      expect(store.sessions['a']!.pinned, isFalse);
      await tester.tap(find.text(en.libraryUndo));
      await tester.pumpAndSettle();
      expect(store.sessions['a']!.pinned, isTrue);
      expect(store.sessions['a']!.status, SessionStatus.active);
    });

    testWidgets('the Archived filter counts and lists archived sessions', (
      tester,
    ) async {
      final store = storeWith(sessions());
      await library(tester, store);
      expect(find.text(en.libraryArchivedGroup(1)), findsOneWidget);
      expect(find.text('Archived one'), findsNothing);
      await tester.tap(find.text(en.libraryArchivedGroup(1)));
      await tester.pumpAndSettle();
      expect(find.text('Archived one'), findsOneWidget);
      await openMore(tester, 'Archived one');
      expect(find.text(en.libraryPin), findsNothing);
      await tester.tap(find.text(en.libraryUnarchive));
      await tester.pumpAndSettle();
      expect(store.sessions['x']!.status, SessionStatus.finished);
      expect(find.text(en.libraryArchivedGroup(0)), findsOneWidget);
      expect(find.text('Archived one'), findsNothing);
      expect(find.text(en.libraryFilterEmpty), findsOneWidget);
      await tester.tap(find.text('${en.libraryFilterAll} (3)'));
      await tester.pumpAndSettle();
      expect(find.text('Archived one'), findsOneWidget);
    });

    testWidgets('a session deleted elsewhere shows the deleted message', (
      tester,
    ) async {
      final store = storeWith(sessions())..strictUpdates = true;
      await library(tester, store);
      store.sessions.remove('a');
      await openMore(tester, 'Alpha active');
      await tester.tap(find.text(en.libraryPin));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryDeleted), findsOneWidget);
      expect(find.text('Alpha active'), findsNothing);
    });

    testWidgets('an update that finds no row also shows the deleted message', (
      tester,
    ) async {
      final store = _GoneStore();
      for (final s in sessions()) {
        store.sessions[s.id] = s;
      }
      await library(tester, store);
      await openMore(tester, 'Alpha active');
      await tester.tap(find.text(en.libraryArchive));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryDeleted), findsOneWidget);
      expect(find.text(en.libraryArchivedSnack), findsNothing);
      expect(store.sessions['a']!.status, SessionStatus.active);
    });

    testWidgets('a failed write keeps the state and says so', (tester) async {
      final store = storeWith(sessions());
      await library(tester, store);
      store.failWrites = true;
      await openMore(tester, 'Alpha active');
      await tester.tap(find.text(en.libraryPin));
      await tester.pumpAndSettle();
      expect(find.text(en.sessionSaveFailed), findsOneWidget);
      expect(store.sessions['a']!.pinned, isFalse);
    });

    testWidgets('320 wide at 2.0 text keeps the sheet and group usable', (
      tester,
    ) async {
      phone(tester, width: 320, height: 640);
      final store = storeWith(sessions());
      store.sessions['a'] = store.sessions['a']!.setPinned(
        true,
        DateTime.now().toUtc(),
      );
      await tester.pumpWidget(app(VuseHome(store: store), scale: 2));
      await tester.pumpAndSettle();
      await openTab(tester, en.designNavLibrary);
      await tester.drag(find.byType(ListView).first, const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.libraryMoreFor('Alpha active')));
      await tester.pumpAndSettle();
      expect(find.text(en.libraryUnpin), findsOneWidget);
      expect(find.text(en.libraryArchive), findsOneWidget);
      expect(find.text(en.libraryDeleteAction), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('History', () {
    testWidgets('saved and compared answers are labelled', (tester) async {
      phone(tester, height: 3000);
      final compared = fixtureChecked().recordSelfCheck(
        SelfCheck(
          marks: const [],
          note: 'Matches my notes.',
          at: fixtureAt(70),
        ),
        fixtureAt(70),
      );
      final store = storeWith([
        fixtureSelfChecked(),
        fixtureChecked(),
        fixturePending(),
      ]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await openTab(tester, en.navHistory);
      expect(
        find.text(
          en.stageWithDate(en.stageSaved, en.historyComparedWithSource),
        ),
        findsOneWidget,
      );
      expect(find.text(en.stageSaved), findsNothing);
      expect(find.text(en.historyComparedWithSource), findsNothing);

      final withSelf = storeWith([compared, fixtureSelfChecked()]);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(VuseHome(store: withSelf)));
      await tester.pumpAndSettle();
      await openTab(tester, en.navHistory);
      expect(find.text(en.historyComparedWithSource), findsOneWidget);
      expect(
        find.text(
          en.stageWithDate(en.stageSaved, en.historyComparedWithSource),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a saved answer without a comparison says so alone', (
      tester,
    ) async {
      phone(tester, height: 3000);
      final saved = make(
        's',
        'Saved only',
        stage: SessionStage.saved,
        age: const Duration(minutes: 5),
      );
      await tester.pumpWidget(app(VuseHome(store: storeWith([saved]))));
      await tester.pumpAndSettle();
      await openTab(tester, en.navHistory);
      expect(find.text(en.stageSaved), findsOneWidget);
    });
  });

  group('Settings', () {
    Future<void> pumpSettings(WidgetTester tester, MemoryStore store) async {
      phone(tester, height: 3000);
      await tester.pumpWidget(app(SettingsScreen(store: store)));
      await tester.pumpAndSettle();
      await openSection(tester, 'backup');
    }

    VuseListRow row(WidgetTester tester) =>
        tester.widget<VuseListRow>(find.byKey(const Key('delete-all')));

    testWidgets('delete all asks, can be cancelled and then deletes', (
      tester,
    ) async {
      final store = storeWith([make('a', 'One'), make('b', 'Two')]);
      await pumpSettings(tester, store);
      await tester.ensureVisible(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      expect(row(tester).onTap, isNotNull);
      await tester.tap(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      expect(find.text(en.settingsDeleteAllTitle), findsOneWidget);
      expect(
        find.textContaining('2 sessions will be deleted.'),
        findsOneWidget,
      );
      await tester.tap(find.text(en.cancel));
      await tester.pumpAndSettle();
      expect(store.sessions, hasLength(2));

      await tester.tap(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.settingsDeleteEverything));
      await tester.pumpAndSettle();
      expect(store.sessions, isEmpty);
      expect(find.text(en.settingsDeletedAll), findsOneWidget);
      expect(row(tester).onTap, isNull);
    });

    testWidgets('the singular session is named in the dialog', (tester) async {
      await pumpSettings(tester, storeWith([make('a', 'One')]));
      await tester.ensureVisible(find.byKey(const Key('delete-all')));
      await tester.tap(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 session will be deleted.'), findsOneWidget);
    });

    testWidgets('delete all is disabled when the library is empty', (
      tester,
    ) async {
      await pumpSettings(tester, MemoryStore());
      await tester.ensureVisible(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      expect(row(tester).onTap, isNull);
    });

    testWidgets('Home reloads when Settings closes after delete all', (
      tester,
    ) async {
      phone(tester, height: 3000);
      final store = storeWith([make('a', 'One')]);
      await tester.pumpWidget(app(VuseHome(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.settings));
      await tester.pumpAndSettle();
      await openSection(tester, 'backup');
      await tester.ensureVisible(find.byKey(const Key('delete-all')));
      await tester.tap(find.byKey(const Key('delete-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.settingsDeleteEverything));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(en.designFirstRunPaste), findsOneWidget);
      expect(find.text('One'), findsNothing);
    });
  });

  group('Share routing', () {
    Finder prefilled(String text) => find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text == text,
    );

    testWidgets('a pending share opens Add material pre-filled once', (
      tester,
    ) async {
      phone(tester, height: 1600);
      final inbox = FakeInbox(
        const SharedText(text: 'Shared body text', subject: 'Shared title'),
      );
      final store = MemoryStore();
      await tester.pumpWidget(app(VuseHome(store: store, shareInbox: inbox)));
      await tester.pumpAndSettle();
      expect(inbox.takes, 1);
      expect(prefilled('Shared body text'), findsOneWidget);
      expect(prefilled('Shared title'), findsOneWidget);
    });

    testWidgets('nothing pending leaves Home alone', (tester) async {
      phone(tester, height: 1600);
      final inbox = FakeInbox();
      await tester.pumpWidget(
        app(VuseHome(store: MemoryStore(), shareInbox: inbox)),
      );
      await tester.pumpAndSettle();
      expect(inbox.takes, 1);
      expect(find.text(en.designFirstRunPaste), findsOneWidget);
    });

    testWidgets('a later share opens, and one during a flow is queued', (
      tester,
    ) async {
      phone(tester, height: 1600);
      final inbox = FakeInbox();
      await tester.pumpWidget(
        app(VuseHome(store: MemoryStore(), shareInbox: inbox)),
      );
      await tester.pumpAndSettle();
      inbox.controller.add(
        const SharedText(text: 'First shared', subject: 'One'),
      );
      await tester.pumpAndSettle();
      expect(prefilled('First shared'), findsOneWidget);
      inbox.controller.add(
        const SharedText(text: 'Second shared', subject: 'Two'),
      );
      await tester.pumpAndSettle();
      expect(prefilled('Second shared'), findsNothing);
      expect(prefilled('First shared'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.selfCheckDiscard));
      await tester.pumpAndSettle();
      expect(prefilled('Second shared'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.selfCheckDiscard));
      await tester.pumpAndSettle();
      expect(prefilled('Second shared'), findsNothing);
      expect(find.text(en.designFirstRunPaste), findsOneWidget);
    });

    testWidgets('the subscription is cancelled on dispose', (tester) async {
      phone(tester, height: 1600);
      final inbox = FakeInbox();
      await tester.pumpWidget(
        app(VuseHome(store: MemoryStore(), shareInbox: inbox)),
      );
      await tester.pumpAndSettle();
      expect(inbox.controller.hasListener, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(inbox.controller.hasListener, isFalse);
    });
  });
}
