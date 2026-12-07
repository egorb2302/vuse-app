import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/share_inbox.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/material_screen.dart';

import 'memory_store.dart';

const sourceText =
    'Photosynthesis turns light, water and carbon dioxide into sugar and oxygen.';

Widget host(MemoryStore store, {SharedText? shared}) => VuseApp(
  language: ValueNotifier(const Locale('en')),
  theme: vuseTheme(Brightness.dark),
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => Navigator.push<LearningSession>(
            context,
            MaterialPageRoute(
              builder: (_) => MaterialScreen(store: store, shared: shared),
            ),
          ),
          child: const Text('open material'),
        ),
      ),
    ),
  ),
);

Future<MemoryStore> openMaterial(
  WidgetTester tester, {
  SharedText? shared,
}) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = MemoryStore();
  await tester.pumpWidget(host(store, shared: shared));
  await tester.tap(find.text('open material'));
  await tester.pumpAndSettle();
  return store;
}

class SlowStore extends MemoryStore {
  final gate = Completer<void>();

  @override
  Future<void> save(LearningSession session) async {
    await gate.future;
    await super.save(session);
  }
}

void main() {
  testWidgets('Back with typed text asks before discarding', (tester) async {
    await openMaterial(tester);
    await tester.enterText(find.byType(TextField).at(0), sourceText);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsOneWidget);
    expect(find.byType(MaterialScreen), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsNothing);
    expect(find.byType(MaterialScreen), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
      sourceText,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(MaterialScreen), findsNothing);
    expect(find.text('open material'), findsOneWidget);
  });

  testWidgets('a title alone also counts as unsaved text', (tester) async {
    await openMaterial(tester);
    await tester.enterText(find.byType(TextField).at(1), 'A title');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsOneWidget);
  });

  testWidgets('shared prefilled text is guarded too', (tester) async {
    await openMaterial(
      tester,
      shared: const SharedText(text: sourceText, subject: 'Shared'),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsOneWidget);
  });

  testWidgets('an empty form leaves without a dialog', (tester) async {
    await openMaterial(tester);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsNothing);
    expect(find.byType(MaterialScreen), findsNothing);
  });

  testWidgets('whitespace only counts as empty', (tester) async {
    await openMaterial(tester);
    await tester.enterText(find.byType(TextField).at(0), '   \n ');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this material?'), findsNothing);
    expect(find.byType(MaterialScreen), findsNothing);
  });

  testWidgets('Back while saving neither asks nor leaves', (tester) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = SlowStore();
    await tester.pumpWidget(host(store));
    await tester.tap(find.text('open material'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), sourceText);
    await tester.enterText(find.byType(TextField).at(1), 'Plants');
    await tester.enterText(find.byType(TextField).at(2), 'How do plants eat?');
    await tester.pump();
    await tester.tap(
      find.text(lookupAppLocalizations(const Locale('en')).startExplaining),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Discard this material?'), findsNothing);
    expect(find.byType(MaterialScreen), findsOneWidget);

    store.gate.complete();
    await tester.pumpAndSettle();
    expect(store.sessions, hasLength(1));
    expect(find.byType(MaterialScreen), findsNothing);
    expect(find.text('open material'), findsOneWidget);
  });

  testWidgets('a successful save leaves without a dialog', (tester) async {
    final store = await openMaterial(tester);
    await tester.enterText(find.byType(TextField).at(0), sourceText);
    await tester.enterText(find.byType(TextField).at(1), 'Plants');
    await tester.enterText(find.byType(TextField).at(2), 'How do plants eat?');
    await tester.pump();
    await tester.tap(
      find.text(lookupAppLocalizations(const Locale('en')).startExplaining),
    );
    await tester.pumpAndSettle();
    expect(store.sessions, hasLength(1));
    expect(find.text('Discard this material?'), findsNothing);
    expect(find.byType(MaterialScreen), findsNothing);
  });
}
