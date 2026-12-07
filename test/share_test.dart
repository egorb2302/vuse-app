import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/share_inbox.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/material_screen.dart';

import 'memory_store.dart';

const channel = MethodChannel('dev.vuse.vuse/share');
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

void mockTake(Future<Object?> Function(MethodCall call) handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

Future<void> deliver(String method, Object? arguments) async {
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, arguments),
  );
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(channel.name, message, (_) {});
}

void mockClipboard(String? text) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return text == null ? null : <String, Object?>{'text': text};
        }
        return null;
      });
}

TextField sourceField(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).first);

void main() {
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, null)
      ..setMockMethodCallHandler(SystemChannels.platform, null);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceShareInbox.take', () {
    test('decodes a valid item and trims it', () async {
      mockTake((_) async => {'text': '  Some text  ', 'subject': ' Title '});
      final item = await DeviceShareInbox().take();
      expect(item?.text, 'Some text');
      expect(item?.subject, 'Title');
    });

    test('returns null when nothing is pending', () async {
      mockTake((_) async => null);
      expect(await DeviceShareInbox().take(), isNull);
    });

    test('wrong types give null or an empty subject', () async {
      mockTake((_) async => 'text');
      expect(await DeviceShareInbox().take(), isNull);
      mockTake((_) async => {'text': 5, 'subject': 'x'});
      expect(await DeviceShareInbox().take(), isNull);
      mockTake((_) async => {'text': 'Body', 'subject': 7});
      final item = await DeviceShareInbox().take();
      expect(item?.text, 'Body');
      expect(item?.subject, '');
    });

    test('empty or blank text is dropped', () async {
      mockTake((_) async => {'text': '  \n ', 'subject': 'x'});
      expect(await DeviceShareInbox().take(), isNull);
    });

    test('platform errors give null', () async {
      mockTake((_) async => throw PlatformException(code: 'boom'));
      expect(await DeviceShareInbox().take(), isNull);
    });

    test('a missing plugin gives null', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      expect(await DeviceShareInbox().take(), isNull);
    });
  });

  group('DeviceShareInbox.incoming', () {
    test('emits items pushed from the platform', () async {
      final inbox = DeviceShareInbox();
      final seen = <SharedText>[];
      final sub = inbox.incoming.listen(seen.add);
      await deliver('shared', {'text': ' Pushed ', 'subject': 'S'});
      await deliver('shared', {'text': '', 'subject': 'S'});
      await deliver('shared', 'junk');
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen, hasLength(1));
      expect(seen.single.text, 'Pushed');
      expect(seen.single.subject, 'S');
    });
  });

  group('MaterialScreen', () {
    Future<void> open(
      WidgetTester tester, {
      SharedText? shared,
      String language = 'en',
      double scale = 1,
      Size size = const Size(412, 1400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          MaterialScreen(store: MemoryStore(), shared: shared),
          language: language,
          scale: scale,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('pre-fills shared text and shows where it came from', (
      tester,
    ) async {
      await open(
        tester,
        shared: const SharedText(
          text: 'A short passage that came from another app.',
          subject: 'Shared title',
        ),
      );
      expect(find.text(en.materialFromOtherApp), findsOneWidget);
      expect(find.text('Shared title'), findsOneWidget);
      expect(
        find.text('A short passage that came from another app.'),
        findsOneWidget,
      );
      expect(find.textContaining('Only the first'), findsNothing);
    });

    testWidgets('has no origin line without shared text', (tester) async {
      await open(tester);
      expect(find.text(en.materialFromOtherApp), findsNothing);
    });

    testWidgets('long shared text is cut cleanly with a notice', (
      tester,
    ) async {
      final text = '${'a' * 11999}😀${'b' * 50}';
      await open(
        tester,
        shared: SharedText(text: text, subject: 'T' * 120),
      );
      final kept = sourceField(tester).controller!.text;
      expect(kept.length, 11999);
      expect(kept.codeUnits.last, 0x61);
      expect(find.text(en.materialTrimmedNotice(12000)), findsOneWidget);
      expect(find.textContaining('12,000'), findsOneWidget);
      final title = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(title.controller!.text.length, 80);
    });

    testWidgets('text exactly at the limit gets no notice', (tester) async {
      await open(tester, shared: SharedText(text: 'a' * 12000));
      expect(sourceField(tester).controller!.text.length, 12000);
      expect(find.textContaining('Only the first'), findsNothing);
    });

    testWidgets('Paste fills an empty field from the clipboard', (
      tester,
    ) async {
      mockClipboard('Pasted from the clipboard.');
      await open(tester);
      await tester.tap(find.text(en.materialPaste));
      await tester.pumpAndSettle();
      expect(
        sourceField(tester).controller!.text,
        'Pasted from the clipboard.',
      );
    });

    testWidgets('Paste inserts at the cursor', (tester) async {
      mockClipboard('MID');
      await open(
        tester,
        shared: const SharedText(text: 'Start of the text and the end.'),
      );
      final controller = sourceField(tester).controller!;
      controller.selection = const TextSelection.collapsed(offset: 5);
      await tester.tap(find.text(en.materialPaste));
      await tester.pumpAndSettle();
      expect(controller.text, 'StartMID of the text and the end.');
      expect(controller.selection.baseOffset, 8);
    });

    testWidgets('Paste keeps the limit and shows the notice', (tester) async {
      mockClipboard('x' * 13000);
      await open(tester);
      await tester.tap(find.text(en.materialPaste));
      await tester.pumpAndSettle();
      expect(sourceField(tester).controller!.text.length, 12000);
      expect(find.textContaining('Only the first'), findsOneWidget);
    });

    testWidgets('an empty clipboard does nothing', (tester) async {
      mockClipboard(null);
      await open(
        tester,
        shared: const SharedText(text: 'Existing text stays put in the form.'),
      );
      await tester.tap(find.text(en.materialPaste));
      await tester.pumpAndSettle();
      expect(
        sourceField(tester).controller!.text,
        'Existing text stays put in the form.',
      );
      expect(find.textContaining('Only the first'), findsNothing);
    });

    testWidgets('Arabic form with the notice has no layout errors', (
      tester,
    ) async {
      await open(
        tester,
        language: 'ar',
        shared: SharedText(text: 'a' * 12500, subject: 'عنوان'),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ActionChip), findsOneWidget);
    });

    testWidgets('320 wide at 2x text has no overflow', (tester) async {
      await open(
        tester,
        scale: 2,
        size: const Size(320, 640),
        shared: SharedText(text: 'a' * 12500, subject: 'Title'),
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
