import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/ui/design.dart';
import 'package:vuse/ui/material_screen.dart';

import 'home_test.dart' show app, en;
import 'memory_store.dart';

void main() {
  const sourceText = 'A short passage that is long enough to be accepted.';

  Future<MemoryStore> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore();
    await tester.pumpWidget(app(MaterialScreen(store: store)));
    await tester.pumpAndSettle();
    return store;
  }

  VoidCallback? start(WidgetTester tester) =>
      tester.widget<XLButton>(find.byType(XLButton)).onPressed;

  testWidgets('the screen says what happens and numbers the steps in order', (
    tester,
  ) async {
    await open(tester);
    expect(find.text(en.materialStepsIntro), findsOneWidget);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    final steps = [
      y(en.materialStepSource),
      y(en.materialStepTitle),
      y(en.materialStepLink),
    ];
    expect(y(en.materialStepsIntro), lessThan(steps[0]));
    expect(steps[0], lessThan(steps[1]));
    expect(steps[1], lessThan(steps[2]));
    expect(steps[2], lessThan(y(en.startExplaining)));
    for (final number in ['1', '2', '3']) {
      expect(find.text(number), findsOneWidget);
    }
    expect(find.text(en.materialOptional), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(en.materialOptional)).dy,
      closeTo(tester.getTopLeft(find.text(en.materialStepLink)).dy, 20),
    );
    expect(
      tester.getTopLeft(find.byType(TextField).at(0)).dy,
      greaterThan(steps[0]),
    );
    expect(
      tester.getTopLeft(find.byType(TextField).at(3)).dy,
      greaterThan(steps[2]),
    );
  });

  testWidgets('the start button waits for the text, title and question', (
    tester,
  ) async {
    final store = await open(tester);
    expect(start(tester), isNull);
    expect(find.text(en.materialNeedText), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'too short');
    await tester.pump();
    expect(start(tester), isNull);
    expect(find.text(en.materialNeedText), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), sourceText);
    await tester.pump();
    expect(start(tester), isNull);
    expect(find.text(en.materialNeedText), findsNothing);
    expect(find.text(en.materialNeedTitle), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'A title');
    await tester.pump();
    expect(start(tester), isNull);
    expect(find.text(en.materialNeedQuestion), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(2), 'What is it?');
    await tester.pump();
    expect(start(tester), isNotNull);
    expect(find.text(en.materialNeedText), findsNothing);
    expect(find.text(en.materialNeedTitle), findsNothing);
    expect(find.text(en.materialNeedQuestion), findsNothing);

    await tester.enterText(find.byType(TextField).at(1), '   ');
    await tester.pump();
    expect(start(tester), isNull);
    expect(find.text(en.materialNeedTitle), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'A title');
    await tester.pump();
    await tester.tap(find.text(en.startExplaining));
    await tester.pumpAndSettle();
    expect(store.sessions, hasLength(1));
  });

  testWidgets('an empty link never blocks the start', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), sourceText);
    await tester.enterText(find.byType(TextField).at(1), 'A title');
    await tester.enterText(find.byType(TextField).at(2), 'What is it?');
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(3)).controller!.text,
      '',
    );
    expect(start(tester), isNotNull);
  });

  testWidgets('the link label and hint sit evenly inside the field', (
    tester,
  ) async {
    await open(tester);
    final field = find.byType(TextField).at(3);
    final box = tester.getRect(
      find.descendant(of: field, matching: find.byType(InputDecorator)),
    );
    final label = tester.getRect(find.text(en.materialLinkLabel));
    final hint = tester.getRect(find.text(en.materialLinkHint));
    final helper = tester.getRect(find.text(en.materialLinkHelper));
    final above = label.top - box.top;
    final below = helper.top - 8 - hint.bottom;
    expect((above - below).abs(), lessThanOrEqualTo(4));
    expect(label.bottom, lessThanOrEqualTo(hint.top));
    expect(box.contains(label.center), isTrue);
  });
}
