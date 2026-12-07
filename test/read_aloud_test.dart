import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/read_aloud.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/session_screen.dart';

import 'memory_store.dart';
import 'return_fakes.dart';

Future<MemoryStore> openSession(
  WidgetTester tester,
  FakeReadAloud reader, {
  LearningSession? session,
}) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = MemoryStore();
  final opened = session ?? returnSession();
  store.sessions[opened.id] = opened;
  await tester.pumpWidget(
    returnApp(
      ReturnHost(
        SessionScreen(initialSession: opened, store: store, readAloud: reader),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(en.readSourceAgain));
  await tester.pumpAndSettle();
  return store;
}

final listen = find.byKey(const Key('read-aloud'));

void main() {
  testWidgets('Listen reads the source in its language and Stop ends it', (
    tester,
  ) async {
    final reader = FakeReadAloud()..hold = true;
    await openSession(tester, reader);
    expect(find.byTooltip(en.readAloudListen), findsOneWidget);
    await tester.tap(listen);
    await tester.pump();
    expect(reader.spoken, [(returnSource, 'en')]);
    expect(find.byTooltip(en.readAloudStop), findsOneWidget);
    expect(find.byTooltip(en.readAloudListen), findsNothing);
    await tester.tap(listen);
    await tester.pumpAndSettle();
    expect(reader.stops, 1);
    expect(find.byTooltip(en.readAloudListen), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a finished reading returns the button to Listen', (
    tester,
  ) async {
    final reader = FakeReadAloud();
    await openSession(tester, reader);
    await tester.tap(listen);
    await tester.pumpAndSettle();
    expect(find.byTooltip(en.readAloudListen), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('no voice and unavailable explain themselves', (tester) async {
    final reader = FakeReadAloud()..outcome = ReadAloudOutcome.noVoice;
    await openSession(tester, reader);
    await tester.tap(listen);
    await tester.pumpAndSettle();
    expect(find.text(en.readAloudNoVoice), findsOneWidget);
    expect(find.byTooltip(en.readAloudListen), findsOneWidget);
    reader.outcome = ReadAloudOutcome.unavailable;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(listen);
    await tester.pumpAndSettle();
    expect(find.text(en.readAloudUnavailable), findsOneWidget);
  });

  testWidgets('the language follows the script of the source', (tester) async {
    final reader = FakeReadAloud();
    final russian = LearningSession(
      id: 'ru',
      title: 'Русский',
      goal: 'Объясни идею своими словами.',
      source: 'Пустая ошибка означает, что ошибки не было. Вызывающий код решает, что делать дальше.',
      transferQuestion: 'Что изменится?',
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );
    await openSession(tester, reader, session: russian);
    await tester.tap(listen);
    await tester.pumpAndSettle();
    expect(reader.spoken.single.$2, 'ru');
  });

  testWidgets('closing the reader stops the speech', (tester) async {
    final reader = FakeReadAloud()..hold = true;
    await openSession(tester, reader);
    await tester.tap(listen);
    await tester.pump();
    final before = reader.stops;
    await tester.tap(find.text(en.backToLearning));
    await tester.pumpAndSettle();
    expect(reader.stops, greaterThan(before));
  });

  testWidgets('going to the background stops the speech', (tester) async {
    final reader = FakeReadAloud()..hold = true;
    await openSession(tester, reader);
    await tester.tap(listen);
    await tester.pump();
    final before = reader.stops;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(reader.stops, greaterThan(before));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the session screen stops the speech', (tester) async {
    final reader = FakeReadAloud();
    await openSession(tester, reader);
    await tester.tap(find.text(en.backToLearning));
    await tester.pumpAndSettle();
    final before = reader.stops;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(reader.stops, greaterThan(before));
  });
}
