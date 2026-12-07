import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/links.dart';
import 'package:vuse/data/share_inbox.dart';
import 'package:vuse/data/text_import.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/components.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/material_screen.dart';

import 'memory_store.dart';

final en = lookupAppLocalizations(const Locale('en'));
const importChannel = MethodChannel('dev.vuse.vuse/textimport');
const linksChannel = MethodChannel('dev.vuse.vuse/links');

class FakeImport implements TextImport {
  FakeImport({this.result, this.error});
  ImportedText? result;
  TextImportProblem? error;
  int calls = 0;

  @override
  Future<ImportedText?> pick() async {
    calls++;
    if (error != null) throw TextImportException(error!);
    return result;
  }
}

class FakeLinks implements Links {
  FakeLinks(this.answer);
  bool answer;
  final opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return answer;
  }
}

Widget app(Widget home, {String language = 'en', double scale = 1}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

TextField fieldAt(WidgetTester tester, int index) =>
    tester.widget<TextField>(find.byType(TextField).at(index));

void mockPick(Future<Object?> Function(MethodCall call) handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(importChannel, handler);
}

Uint8List utf8Bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(importChannel, null)
      ..setMockMethodCallHandler(linksChannel, null);
  });

  group('validWebLink', () {
    test('accepts http and https links with a host', () {
      expect(
        validWebLink('https://example.com/a?b=1'),
        'https://example.com/a?b=1',
      );
      expect(validWebLink('  http://example.org  '), 'http://example.org');
      expect(validWebLink('HTTPS://Example.com'), 'HTTPS://Example.com');
    });

    test('rejects everything else', () {
      expect(validWebLink(''), isNull);
      expect(validWebLink(null), isNull);
      expect(validWebLink('example.com'), isNull);
      expect(validWebLink('ftp://example.com/file'), isNull);
      expect(validWebLink('javascript:alert(1)'), isNull);
      expect(validWebLink('intent://example.com#Intent;end'), isNull);
      expect(validWebLink('https://'), isNull);
      expect(validWebLink('https://exa mple.com'), isNull);
      expect(validWebLink('see https://example.com'), isNull);
    });

    test('limits the length to 2048', () {
      final ok = 'https://example.com/${'a' * (2048 - 20)}';
      expect(ok.length, 2048);
      expect(validWebLink(ok), ok);
      expect(validWebLink('${ok}a'), isNull);
    });
  });

  group('DeviceLinks', () {
    test('sends the url and returns the answer', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(linksChannel, (call) async {
            calls.add(call);
            return true;
          });
      expect(await const DeviceLinks().open('https://example.com'), isTrue);
      expect(calls.single.method, 'open');
      expect(calls.single.arguments, {'url': 'https://example.com'});
    });

    test('false, errors and a missing plugin all give false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(linksChannel, (_) async => false);
      expect(await const DeviceLinks().open('https://example.com'), isFalse);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            linksChannel,
            (_) async => throw PlatformException(code: 'x'),
          );
      expect(await const DeviceLinks().open('https://example.com'), isFalse);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(linksChannel, null);
      expect(await const DeviceLinks().open('https://example.com'), isFalse);
    });

    test('an invalid url never reaches the platform', () async {
      var called = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(linksChannel, (_) async {
            called = true;
            return true;
          });
      expect(await const DeviceLinks().open('javascript:1'), isFalse);
      expect(called, isFalse);
    });
  });

  group('text decoding', () {
    test('decodes UTF-8', () {
      expect(
        decodeImportedText('a.txt', utf8Bytes('Zażółć 日本語 😀')).text,
        'Zażółć 日本語 😀',
      );
    });

    test('strips a BOM', () {
      final bytes = Uint8List.fromList([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode('Hello'),
      ]);
      expect(decodeImportedText('a.txt', bytes).text, 'Hello');
    });

    test('normalises CRLF and lone CR to LF', () {
      expect(
        decodeImportedText('a.txt', utf8Bytes('a\r\nb\rc\nd')).text,
        'a\nb\nc\nd',
      );
    });

    test('malformed UTF-8 is not text', () {
      expect(
        () => decodeImportedText(
          'a.txt',
          Uint8List.fromList([0x61, 0xff, 0xfe, 0x62]),
        ),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.notText,
          ),
        ),
      );
    });

    test('NUL is not text', () {
      expect(
        () => decodeImportedText('a.txt', utf8Bytes('ab\u0000cd')),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.notText,
          ),
        ),
      );
    });

    test('more than 1 MiB is too large', () {
      expect(
        () => decodeImportedText('a.txt', Uint8List(textImportMaxBytes + 1)),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.tooLarge,
          ),
        ),
      );
      expect(
        decodeImportedText(
          'a.txt',
          Uint8List.fromList(List.filled(textImportMaxBytes, 0x61)),
        ).text.length,
        textImportMaxBytes,
      );
    });

    test('file name rules', () {
      for (final name in ['a.txt', 'A.TXT', 'n.md', 'n.MarkDown', 'x.text']) {
        expect(isTextFileName(name), isTrue, reason: name);
      }
      for (final name in ['a.pdf', 'txt', 'a.txt.exe', 'a.mdx', '']) {
        expect(isTextFileName(name), isFalse, reason: name);
      }
    });

    test('title comes from the name without its extension', () {
      expect(
        const ImportedText(name: 'My notes.md', text: '').titleFromName,
        'My notes',
      );
      expect(
        const ImportedText(name: 'a.b.txt', text: '').titleFromName,
        'a.b',
      );
      expect(
        const ImportedText(name: 'plain', text: '').titleFromName,
        'plain',
      );
      expect(const ImportedText(name: '.txt', text: '').titleFromName, '.txt');
    });
  });

  group('DeviceTextImport channel', () {
    test('decodes name and bytes', () async {
      final calls = <String>[];
      mockPick((call) async {
        calls.add(call.method);
        return {
          'name': 'notes.md',
          'bytes': utf8Bytes('Line one\r\nLine two'),
          'type': 'text/markdown',
        };
      });
      final file = await const DeviceTextImport().pick();
      expect(calls, ['pick']);
      expect(file?.name, 'notes.md');
      expect(file?.text, 'Line one\nLine two');
    });

    test('cancelled gives null', () async {
      mockPick((_) async => throw PlatformException(code: 'cancelled'));
      expect(await const DeviceTextImport().pick(), isNull);
      mockPick((_) async => null);
      expect(await const DeviceTextImport().pick(), isNull);
    });

    test('error codes map to problems', () async {
      Future<TextImportProblem?> problem(String code) async {
        mockPick((_) async => throw PlatformException(code: code));
        try {
          await const DeviceTextImport().pick();
        } on TextImportException catch (error) {
          return error.problem;
        }
        return null;
      }

      expect(await problem('too_large'), TextImportProblem.tooLarge);
      expect(await problem('not_text'), TextImportProblem.notText);
      expect(await problem('unreadable'), TextImportProblem.unreadable);
      expect(await problem('whatever'), TextImportProblem.unreadable);
    });

    test('a stalled document provider times out as unreadable', () async {
      final stalled = Completer<Object?>();
      mockPick((_) => stalled.future);
      await expectLater(
        const DeviceTextImport(timeout: Duration(milliseconds: 50)).pick(),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.unreadable,
          ),
        ),
      );
    });

    test('a missing plugin or a malformed answer is unreadable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(importChannel, null);
      await expectLater(
        const DeviceTextImport().pick(),
        throwsA(isA<TextImportException>()),
      );
      mockPick((_) async => 'junk');
      await expectLater(
        const DeviceTextImport().pick(),
        throwsA(isA<TextImportException>()),
      );
      mockPick((_) async => {'name': 3, 'bytes': 'x'});
      await expectLater(
        const DeviceTextImport().pick(),
        throwsA(isA<TextImportException>()),
      );
    });

    test('a generic type needs a text file name', () async {
      mockPick(
        (_) async => {
          'name': 'scan.pdf',
          'bytes': utf8Bytes('hello'),
          'type': 'application/octet-stream',
        },
      );
      await expectLater(
        const DeviceTextImport().pick(),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.notText,
          ),
        ),
      );
      mockPick(
        (_) async => {
          'name': 'ok.TXT',
          'bytes': utf8Bytes('hello'),
          'type': 'application/octet-stream',
        },
      );
      expect((await const DeviceTextImport().pick())?.text, 'hello');
      mockPick(
        (_) async => {
          'name': 'noext',
          'bytes': utf8Bytes('hello'),
          'type': 'text/plain',
        },
      );
      expect((await const DeviceTextImport().pick())?.text, 'hello');
    });

    test('bad bytes from the platform are not text', () async {
      mockPick(
        (_) async => {
          'name': 'a.txt',
          'bytes': Uint8List.fromList([0xc3, 0x28]),
          'type': 'text/plain',
        },
      );
      await expectLater(
        const DeviceTextImport().pick(),
        throwsA(
          isA<TextImportException>().having(
            (e) => e.problem,
            'problem',
            TextImportProblem.notText,
          ),
        ),
      );
    });
  });

  group('MaterialScreen link and import', () {
    const sourceText = 'A short passage that is long enough to be accepted.';

    Future<MemoryStore> open(
      WidgetTester tester, {
      SharedText? shared,
      TextImport? textImport,
      String language = 'en',
      double scale = 1,
      Size size = const Size(412, 2400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemoryStore();
      await tester.pumpWidget(
        app(
          MaterialScreen(
            store: store,
            shared: shared,
            textImport: textImport ?? FakeImport(),
          ),
          language: language,
          scale: scale,
        ),
      );
      await tester.pumpAndSettle();
      return store;
    }

    Future<void> fillAndStart(
      WidgetTester tester, {
      String link = '',
      bool source = true,
    }) async {
      if (source) {
        await tester.enterText(find.byType(TextField).at(0), sourceText);
      }
      if (fieldAt(tester, 1).controller!.text.isEmpty) {
        await tester.enterText(find.byType(TextField).at(1), 'A title');
      }
      await tester.enterText(find.byType(TextField).at(2), 'What is it?');
      if (link.isNotEmpty) {
        await tester.enterText(find.byType(TextField).at(3), link);
      }
      await tester.pump();
      await tester.tap(find.text(en.startExplaining));
      await tester.pumpAndSettle();
    }

    testWidgets('the link field is optional and uses the url keyboard', (
      tester,
    ) async {
      final store = await open(tester);
      expect(fieldAt(tester, 3).keyboardType, TextInputType.url);
      await fillAndStart(tester);
      expect(find.text(en.materialLinkInvalid), findsNothing);
      expect(store.sessions.values.single.sourceUrl, '');
    });

    testWidgets('a valid link is trimmed and stored on the session', (
      tester,
    ) async {
      final store = await open(tester);
      await fillAndStart(tester, link: '  https://example.com/page  ');
      expect(
        store.sessions.values.single.sourceUrl,
        'https://example.com/page',
      );
    });

    for (final bad in [
      'example.com',
      'ftp://example.com/a',
      'javascript:alert(1)',
      'https://example.com/${'a' * 2100}',
    ]) {
      testWidgets(
        'rejects "${bad.length > 40 ? 'a link over the limit' : bad}"',
        (tester) async {
          final store = await open(tester);
          await fillAndStart(tester, link: bad);
          expect(find.text(en.materialLinkInvalid), findsOneWidget);
          expect(store.sessions, isEmpty);
        },
      );
    }

    testWidgets('a shared bare URL lands in the link field', (tester) async {
      await open(
        tester,
        shared: const SharedText(
          text: 'https://example.com/article',
          subject: 'Article',
        ),
      );
      expect(fieldAt(tester, 0).controller!.text, '');
      expect(
        fieldAt(tester, 3).controller!.text,
        'https://example.com/article',
      );
      expect(find.text(en.referenceHint), findsOneWidget);
      expect(find.text(en.materialFromOtherApp), findsOneWidget);
    });

    testWidgets('a bare URL shared with a title is saved as the link', (
      tester,
    ) async {
      final store = await open(
        tester,
        shared: const SharedText(
          text: 'https://example.com/article',
          subject: 'Article',
        ),
      );
      await fillAndStart(tester);
      expect(
        store.sessions.values.single.sourceUrl,
        'https://example.com/article',
      );
    });

    testWidgets('text with a trailing URL stays in the source', (tester) async {
      const text = 'A useful paragraph worth learning.\nhttps://example.com/a';
      await open(tester, shared: const SharedText(text: text));
      expect(fieldAt(tester, 0).controller!.text, text);
      expect(fieldAt(tester, 3).controller!.text, '');
    });

    testWidgets('Import fills the source, title and file line', (tester) async {
      final import = FakeImport(
        result: const ImportedText(
          name: 'Graph notes.md',
          text: '$sourceText\n',
        ),
      );
      await open(tester, textImport: import);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(import.calls, 1);
      expect(fieldAt(tester, 0).controller!.text, sourceText);
      expect(fieldAt(tester, 1).controller!.text, 'Graph notes');
      expect(find.text(en.materialFromFile('Graph notes.md')), findsOneWidget);
    });

    testWidgets('Import keeps a title that is already there', (tester) async {
      final import = FakeImport(
        result: const ImportedText(name: 'file.txt', text: sourceText),
      );
      await open(
        tester,
        textImport: import,
        shared: const SharedText(text: '', subject: 'My title'),
      );
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(fieldAt(tester, 1).controller!.text, 'My title');
      expect(fieldAt(tester, 0).controller!.text, sourceText);
    });

    testWidgets('cancelling does nothing', (tester) async {
      final import = FakeImport();
      await open(tester, textImport: import);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(import.calls, 1);
      expect(fieldAt(tester, 0).controller!.text, '');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(en.materialImportUnreadable), findsNothing);
      expect(find.textContaining('From a file'), findsNothing);
    });

    for (final entry in {
      TextImportProblem.tooLarge: en.materialImportTooLarge,
      TextImportProblem.notText: en.materialImportNotText,
      TextImportProblem.unreadable: en.materialImportUnreadable,
    }.entries) {
      testWidgets('shows the ${entry.key.name} notice', (tester) async {
        await open(tester, textImport: FakeImport(error: entry.key));
        await tester.tap(find.text(en.materialImportFile));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
        expect(fieldAt(tester, 0).controller!.text, '');
      });
    }

    testWidgets('a later success clears the error notice', (tester) async {
      final import = FakeImport(error: TextImportProblem.notText);
      await open(tester, textImport: import);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(find.text(en.materialImportNotText), findsOneWidget);
      import
        ..error = null
        ..result = const ImportedText(name: 'a.txt', text: sourceText);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(find.text(en.materialImportNotText), findsNothing);
    });

    testWidgets('existing source text asks before it is replaced: Replace', (
      tester,
    ) async {
      final import = FakeImport(
        result: const ImportedText(
          name: 'new.txt',
          text: 'The text from the file, long enough.',
        ),
      );
      await open(
        tester,
        textImport: import,
        shared: const SharedText(text: sourceText),
      );
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      expect(find.text(en.materialReplaceTitle), findsOneWidget);
      expect(fieldAt(tester, 0).controller!.text, sourceText);
      await tester.tap(find.text(en.materialReplaceConfirm));
      await tester.pumpAndSettle();
      expect(
        fieldAt(tester, 0).controller!.text,
        'The text from the file, long enough.',
      );
      expect(find.text(en.materialFromFile('new.txt')), findsOneWidget);
    });

    testWidgets('existing source text asks before it is replaced: Keep mine', (
      tester,
    ) async {
      final import = FakeImport(
        result: const ImportedText(
          name: 'new.txt',
          text: 'The text from the file, long enough.',
        ),
      );
      await open(
        tester,
        textImport: import,
        shared: const SharedText(text: sourceText),
      );
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.materialReplaceKeep));
      await tester.pumpAndSettle();
      expect(fieldAt(tester, 0).controller!.text, sourceText);
      expect(find.textContaining('From a file'), findsNothing);
      expect(fieldAt(tester, 1).controller!.text, '');
    });

    testWidgets('a long file is cut at 12,000 with the notice', (tester) async {
      final import = FakeImport(
        result: ImportedText(
          name: 'big.txt',
          text: '${'a' * 11999}😀${'b' * 50}',
        ),
      );
      await open(tester, textImport: import);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      final kept = fieldAt(tester, 0).controller!.text;
      expect(kept.length, 11999);
      expect(kept.codeUnits.last, 0x61);
      expect(find.text(en.materialTrimmedNotice(12000)), findsOneWidget);
    });

    testWidgets('the imported source can be saved', (tester) async {
      final import = FakeImport(
        result: const ImportedText(name: 'Imported.txt', text: sourceText),
      );
      final store = await open(tester, textImport: import);
      await tester.tap(find.text(en.materialImportFile));
      await tester.pumpAndSettle();
      await fillAndStart(tester, source: false);
      final saved = store.sessions.values.single;
      expect(saved.source, sourceText);
      expect(saved.title, 'Imported');
    });

    testWidgets('Arabic form with the new controls has no layout errors', (
      tester,
    ) async {
      final import = FakeImport(
        result: const ImportedText(name: 'ملف.txt', text: sourceText),
      );
      await open(
        tester,
        language: 'ar',
        textImport: import,
        size: const Size(412, 915),
      );
      await tester.tap(find.byIcon(Icons.upload_file));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('320 wide at 2x text has no overflow with the new controls', (
      tester,
    ) async {
      final import = FakeImport(error: TextImportProblem.tooLarge);
      await open(
        tester,
        scale: 2,
        size: const Size(320, 640),
        textImport: import,
      );
      await tester.scrollUntilVisible(
        find.byIcon(Icons.upload_file),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.upload_file));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Open original', () {
    Future<void> openSheet(
      WidgetTester tester,
      String url,
      FakeLinks links, {
      Size size = const Size(412, 915),
      double scale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => showSource(
                    context,
                    title: 'Title',
                    source: 'A short source passage.',
                    label: 'Your material',
                    url: url,
                    links: links,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          scale: scale,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('is shown for a valid link and calls the opener', (
      tester,
    ) async {
      final links = FakeLinks(true);
      await openSheet(tester, 'https://example.com/a', links);
      expect(find.text(en.openOriginal), findsOneWidget);
      expect(
        tester.getSize(find.byType(TextButton).last).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.text(en.openOriginal));
      await tester.pumpAndSettle();
      expect(links.opened, ['https://example.com/a']);
      expect(find.text(en.openOriginalFailed), findsNothing);
    });

    testWidgets('a false answer shows the snack bar', (tester) async {
      final links = FakeLinks(false);
      await openSheet(tester, 'https://example.com/a', links);
      await tester.tap(find.text(en.openOriginal));
      await tester.pumpAndSettle();
      expect(links.opened, hasLength(1));
      expect(find.text(en.openOriginalFailed), findsOneWidget);
    });

    for (final url in [
      '',
      'javascript:alert(1)',
      'ftp://example.com/x',
      'example.com',
    ]) {
      testWidgets('is hidden for "$url"', (tester) async {
        final links = FakeLinks(true);
        await openSheet(tester, url, links);
        expect(find.text(en.openOriginal), findsNothing);
        expect(links.opened, isEmpty);
      });
    }

    testWidgets('320 wide at 2x text has no overflow', (tester) async {
      await openSheet(
        tester,
        'https://example.com/a',
        FakeLinks(true),
        size: const Size(320, 640),
        scale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
