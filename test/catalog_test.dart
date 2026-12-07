import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/text_import.dart';
import 'package:vuse/data/topic_import.dart';
import 'package:vuse/data/topics.dart';
import 'package:vuse/data/wiki_catalog.dart';
import 'package:vuse/ui/app.dart';

import 'home_test.dart' show app, en;
import 'library_test.dart' show openTab, phone;
import 'memory_store.dart';

const _article =
    'Photosynthesis is how plants, algae and some bacteria turn light into '
    'chemical energy. They take in water and carbon dioxide and release '
    'oxygen. The sugar they make feeds the plant and, through food chains, '
    'most life on Earth.';

class FakeWiki implements WikiSource {
  FakeWiki({this.problem});
  WikiProblem? problem;
  final asked = <WikiTopic>[];

  @override
  Future<WikiArticle> fetch(WikiTopic topic) async {
    asked.add(topic);
    final failure = problem;
    if (failure != null) throw WikiException(failure);
    return const WikiArticle(text: _article);
  }
}

class FakeTopicFile implements TextImport {
  FakeTopicFile(this.file);
  ImportedText? file;

  @override
  Future<ImportedText?> pick() async => file;
}

const _file = ImportedText(
  name: 'biology.md',
  text:
      '# Biology\n'
      '## Cell membrane\n'
      'The cell membrane separates the inside of a cell from its surroundings '
      'and controls what goes in and out.\n'
      'Question: What does the membrane control?\n'
      '## Mitosis\n'
      'Mitosis is the part of cell division in which copied chromosomes are '
      'split into two new nuclei.\n'
      '## Empty\n'
      'Too short.\n',
);

Future<void> openCatalog(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(app(home));
  await tester.pumpAndSettle();
  await openTab(tester, en.designNavLibrary);
  await tester.tap(find.byTooltip(en.libraryCatalog));
  await tester.pumpAndSettle();
}

Finder chip(String label) => find.widgetWithText(FilterChip, label);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadWikiCatalog('en');
  });

  testWidgets('Wikipedia topics open with the article text and attribution', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore();
    final wiki = FakeWiki();
    await openCatalog(tester, VuseHome(store: store, wikiSource: wiki));

    await tester.ensureVisible(chip(en.catalogCatScience));
    await tester.tap(chip(en.catalogCatScience));
    await tester.pumpAndSettle();
    expect(find.textContaining(en.catalogWikiNotice), findsOneWidget);
    expect(find.text(preparedTopicsFor('en').first.title), findsNothing);

    await tester.enterText(find.byType(TextField), 'photosynth');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photosynthesis'));
    await tester.pumpAndSettle();

    expect(wiki.asked.single.title, 'Photosynthesis');
    expect(find.text(_article), findsOneWidget);
    expect(
      find.textContaining(en.catalogWikiLabel('Photosynthesis')),
      findsOneWidget,
    );
    await tester.tap(find.text(en.readyToExplain));
    await tester.pumpAndSettle();

    final session = store.sessions.values.single;
    expect(session.title, 'Photosynthesis');
    expect(session.source, _article);
    expect(session.sourceUrl, 'https://en.wikipedia.org/wiki/Photosynthesis');
    expect(session.sourceLabel, contains('CC BY-SA 4.0'));
    expect(session.goal, en.catalogTopicQuestion('Photosynthesis'));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(en.catalogStarted), findsOneWidget);
  });

  testWidgets('a failed article load explains why and can retry', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore();
    final wiki = FakeWiki(problem: WikiProblem.busy);
    await openCatalog(tester, VuseHome(store: store, wikiSource: wiki));

    await tester.enterText(find.byType(TextField), 'photosynth');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photosynthesis'));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogWikiBusy), findsOneWidget);
    expect(store.sessions, isEmpty);

    wiki.problem = null;
    await tester.tap(find.text(en.catalogRetry));
    await tester.pumpAndSettle();
    expect(wiki.asked, hasLength(2));
    expect(find.text(_article), findsOneWidget);
  });

  testWidgets('an imported topic file shows under Your topics and starts', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore();
    await openCatalog(
      tester,
      VuseHome(store: store, topicImport: FakeTopicFile(_file)),
    );

    await tester.tap(chip(en.catalogYours));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogYoursEmpty), findsOneWidget);

    await tester.tap(find.byTooltip(en.catalogImport));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogImportExample), findsOneWidget);
    await tester.tap(find.text(en.catalogImportChoose));
    await tester.pumpAndSettle();

    expect(
      find.text('${en.catalogImported(2)} ${en.catalogImportSkipped(1)}'),
      findsOneWidget,
    );
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Cell membrane'), findsOneWidget);
    expect(find.text('Mitosis'), findsOneWidget);
    expect(find.text('Empty'), findsNothing);
    final stored = decodeImportedTopics(store.settings[importedTopicsSetting]);
    expect(stored.map((t) => t.title), ['Cell membrane', 'Mitosis']);

    await tester.tap(find.text('Mitosis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.readyToExplain));
    await tester.pumpAndSettle();
    final session = store.sessions.values.single;
    expect(session.title, 'Mitosis');
    expect(session.goal, en.catalogTopicQuestion('Mitosis'));
    expect(session.sourceLabel, en.yourMaterial);
  });

  testWidgets('imported topics keep their question and can be removed', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore()
      ..settings[importedTopicsSetting] = encodeImportedTopics(
        parseTopicFile(_file).topics,
      );
    await openCatalog(tester, VuseHome(store: store));

    await tester.tap(chip(en.catalogYours));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cell membrane'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.readyToExplain));
    await tester.pumpAndSettle();
    expect(
      store.sessions.values.single.goal,
      'What does the membrane control?',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.catalogRemoveImported));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.catalogRemove));
    await tester.pumpAndSettle();
    expect(find.text('Cell membrane'), findsNothing);
    expect(find.text(en.catalogYoursEmpty), findsOneWidget);
    expect(
      decodeImportedTopics(store.settings[importedTopicsSetting]),
      isEmpty,
    );
    expect(store.sessions, hasLength(1));
  });

  testWidgets('importing the same file again adds nothing and says so', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore()
      ..settings[importedTopicsSetting] = encodeImportedTopics(
        parseTopicFile(_file).topics,
      );
    await openCatalog(
      tester,
      VuseHome(store: store, topicImport: FakeTopicFile(_file)),
    );
    await tester.tap(find.byTooltip(en.catalogImport));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.catalogImportChoose));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogImportDuplicates), findsOneWidget);
    expect(
      decodeImportedTopics(store.settings[importedTopicsSetting]),
      hasLength(2),
    );
  });

  testWidgets('retry after leaving the catalog does nothing', (tester) async {
    phone(tester, height: 1200);
    final store = MemoryStore();
    final wiki = FakeWiki(problem: WikiProblem.offline);
    await openCatalog(tester, VuseHome(store: store, wikiSource: wiki));
    await tester.enterText(find.byType(TextField), 'photosynth');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photosynthesis'));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogWikiOffline), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    if (find.text(en.catalogRetry).evaluate().isNotEmpty) {
      await tester.tap(find.text(en.catalogRetry));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    expect(wiki.asked, hasLength(1));
  });

  testWidgets('a file without usable topics says so and saves nothing', (
    tester,
  ) async {
    phone(tester, height: 1200);
    final store = MemoryStore();
    await openCatalog(
      tester,
      VuseHome(
        store: store,
        topicImport: FakeTopicFile(
          ImportedText(name: 'x.json', text: jsonEncode({'topics': []})),
        ),
      ),
    );
    await tester.tap(find.byTooltip(en.catalogImport));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.catalogImportChoose));
    await tester.pumpAndSettle();
    expect(find.text(en.catalogImportNone), findsOneWidget);
    expect(store.settings.containsKey(importedTopicsSetting), isFalse);
  });

  testWidgets('the catalog fits a small phone at large text', (tester) async {
    phone(tester, width: 320, height: 640);
    await tester.pumpWidget(app(VuseHome(store: MemoryStore()), scale: 2));
    await tester.pumpAndSettle();
    await openTab(tester, en.designNavLibrary);
    await tester.tap(find.byTooltip(en.libraryCatalog));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip(en.catalogImport));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
