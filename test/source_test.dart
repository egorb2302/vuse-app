import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/components.dart';
import 'package:vuse/ui/l10n.dart';

final en = lookupAppLocalizations(const Locale('en'));

Widget host(Widget child, {String language = 'en'}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  home: Scaffold(body: child),
);

final longSource = [
  for (var i = 1; i <= 14; i++)
    'Passage $i explains one more step of the idea in plain words, so the '
        'reader can follow it without the rest of the text.',
].join('\n');

const phrase = 'Passage 13 explains one more step';

Future<void> openSource(WidgetTester tester, String highlight) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showSource(
              context,
              title: 'Nil in Go',
              source: longSource,
              label: 'Test notes',
              highlight: highlight,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

List<String> markedSpans(WidgetTester tester) {
  final marked = <String>[];
  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(SourceText),
      matching: find.byType(RichText),
    ),
  )) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.style?.color != null && span.text != null) {
        marked.add(span.text!);
      }
      return true;
    });
  }
  return marked;
}

Finder sheetScroll() => find
    .descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable))
    .first;

List<Rect> paintedMarks(WidgetTester tester, Finder paint) {
  final box = tester.renderObject<RenderBox>(paint);
  final canvas = TestRecordingCanvas();
  tester.widget<CustomPaint>(paint).painter!.paint(canvas, box.size);
  return [
    for (final call in canvas.invocations)
      if (call.invocation.memberName == #drawRect)
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          call.invocation.positionalArguments.first as Rect,
        )
      else if (call.invocation.memberName == #drawRRect)
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          (call.invocation.positionalArguments.first as RRect).outerRect,
        ),
  ];
}

void main() {
  testWidgets('Show in source marks the exact phrase and scrolls to it', (
    tester,
  ) async {
    await openSource(tester, phrase);
    expect(tester.takeException(), isNull);
    expect(markedSpans(tester), [phrase]);
    final position = tester.state<ScrollableState>(sheetScroll()).position;
    expect(position.pixels, greaterThan(0));
    final target = tester
        .state<SourceTextState>(find.byType(SourceText))
        .phraseTarget()!;
    final rect = MatrixUtils.transformRect(
      target.$1.getTransformTo(null),
      target.$2,
    );
    final viewport = tester.getRect(sheetScroll());
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
    await tester.tap(find.text(en.backToLearning));
    await tester.pumpAndSettle();
    expect(find.byType(SourceText), findsNothing);
  });

  testWidgets('a phrase missing from the source opens the sheet unmarked', (
    tester,
  ) async {
    await openSource(tester, 'words that never appear in the source');
    expect(tester.takeException(), isNull);
    expect(markedSpans(tester), isEmpty);
    expect(
      tester.state<SourceTextState>(find.byType(SourceText)).phraseTarget(),
      isNull,
    );
    expect(tester.state<ScrollableState>(sheetScroll()).position.pixels, 0);
    expect(find.text('Nil in Go'), findsOneWidget);
  });

  for (final language in ['en', 'ar']) {
    testWidgets('$language highlight band sits under a short paragraph', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = language == 'ar' ? 'الماء يغلي' : 'It boils';
      final highlight = language == 'ar' ? 'يغلي' : 'boils';
      await tester.pumpWidget(
        host(
          Padding(
            padding: const EdgeInsets.all(16),
            child: SourceText(source: source, highlight: highlight),
          ),
          language: language,
        ),
      );
      await tester.pumpAndSettle();
      final paint = find.descendant(
        of: find.byType(SourceText),
        matching: find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter != null,
        ),
      );
      expect(paint, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(SourceText),
          matching: find.byType(RichText),
        ),
      );
      Rect boxes(int start, int end) => paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          )
          .map(
            (box) => MatrixUtils.transformRect(
              paragraph.getTransformTo(null),
              box.toRect(),
            ),
          )
          .reduce((a, b) => a.expandToInclude(b));
      final start = source.indexOf(highlight);
      final words = boxes(start, start + highlight.length);
      final line = boxes(0, source.length);
      final screen = tester.getRect(find.byType(SourceText));
      expect(line.width, lessThan(screen.width * 0.6));
      if (language == 'ar') {
        expect(line.right, closeTo(screen.right, 1));
      } else {
        expect(line.left, closeTo(screen.left, 1));
      }
      final marks = paintedMarks(tester, paint);
      expect(marks, hasLength(2));
      for (final mark in marks) {
        expect(mark.left, lessThanOrEqualTo(words.left + 0.5));
        expect(mark.right, greaterThanOrEqualTo(words.right - 0.5));
      }
    });
  }
}
