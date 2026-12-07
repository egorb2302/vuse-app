import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/wiki_catalog.dart';

const _topic = WikiTopic(
  id: 'Q1',
  category: 'science',
  language: 'de',
  title: 'Hammurapi I. (Babylon)',
);

String _answer(String extract) => jsonEncode({
  'query': {
    'pages': [
      {'title': 'X', 'extract': extract},
    ],
  },
});

void main() {
  test('the bundled catalog has every category in every language', () {
    final raw = File('assets/catalog/wikipedia.json').readAsStringSync();
    for (final language in [
      'en',
      'ru',
      'es',
      'pt',
      'fr',
      'de',
      'zh',
      'ja',
      'hi',
      'ar',
    ]) {
      final topics = parseWikiCatalog(raw, language);
      expect(topics.length, greaterThan(950), reason: language);
      expect(topics.map((t) => t.category).toSet(), wikiCategories.toSet());
      expect(topics.every((t) => t.language == language), isTrue);
      expect(topics.map((t) => t.id).toSet(), hasLength(topics.length));
    }
    expect(parseWikiCatalog(raw, 'xx').first.language, 'en');
    expect(parseWikiCatalog('{}', 'en'), isEmpty);
  });

  test('titles drop the disambiguation and links encode the title', () {
    expect(_topic.displayTitle, 'Hammurapi I.');
    expect(_topic.url, 'https://de.wikipedia.org/wiki/Hammurapi_I._(Babylon)');
    const plain = WikiTopic(
      id: 'Q2',
      category: 'science',
      language: 'ru',
      title: 'Фотосинтез',
    );
    expect(plain.displayTitle, 'Фотосинтез');
    expect(Uri.parse(plain.url).pathSegments.last, 'Фотосинтез');
  });

  test('article text loses headings, empty brackets and extra blank lines', () {
    expect(
      cleanWikiText('Light ( ; ) is fast .\n\n\n== History ==\nOld  text.\n'),
      'Light is fast.\n\nOld text.',
    );
    expect(
      cleanWikiText('Hammurabi (; Akkadian: x, c. 1810 BC)'),
      'Hammurabi (Akkadian: x, c. 1810 BC)',
    );
  });

  test('long text is cut at a paragraph, then at a sentence', () {
    expect(boundWikiText('aaaa\n\nbbbb\n\ncccc', 10), 'aaaa\n\nbbbb');
    expect(
      boundWikiText('${'One sentence here. ' * 10}tail', 120),
      endsWith('here.'),
    );
  });

  test('a long intro is used as is in one request', () async {
    final uris = <Uri>[];
    final source = DeviceWikiSource(
      get: (uri) async {
        uris.add(uri);
        return (200, _answer('Intro. ' * 300));
      },
    );
    final article = await source.fetch(_topic);
    expect(article.text, startsWith('Intro.'));
    expect(uris, hasLength(1));
    expect(uris.single.host, 'de.wikipedia.org');
    expect(uris.single.queryParameters['exintro'], '1');
    expect(uris.single.queryParameters['titles'], _topic.title);
  });

  test('a short intro is extended from the article', () async {
    final uris = <Uri>[];
    final source = DeviceWikiSource(
      get: (uri) async {
        uris.add(uri);
        return uri.queryParameters.containsKey('exintro')
            ? (200, _answer('Short intro about the topic. ' * 10))
            : (
                200,
                _answer(
                  'Short intro about the topic. ${'More. ' * 100}\n\n'
                  '== Part ==\n${'Later. ' * 600}\n\n${'Never. ' * 50}',
                ),
              );
      },
    );
    final article = await source.fetch(_topic);
    expect(uris, hasLength(2));
    expect(article.text, contains('Later.'));
    expect(article.text, isNot(contains('Never.')));
    expect(article.text, isNot(contains('==')));
  });

  test('Chinese asks for simplified script, other languages do not', () async {
    final uris = <Uri>[];
    Future<(int, String)> get(Uri uri) async {
      uris.add(uri);
      return (200, _answer('Text. ' * 300));
    }

    await DeviceWikiSource(get: get).fetch(
      const WikiTopic(
        id: 'Q3',
        category: 'science',
        language: 'zh',
        title: '光合作用',
      ),
    );
    await DeviceWikiSource(get: get).fetch(_topic);
    expect(uris.first.queryParameters['variant'], 'zh-cn');
    expect(uris.last.queryParameters.containsKey('variant'), isFalse);
  });

  test('a usable intro survives a failed second request', () async {
    final source = DeviceWikiSource(
      get: (uri) async => uri.queryParameters.containsKey('exintro')
          ? (200, _answer('A usable intro sentence. ' * 20))
          : (429, ''),
    );
    expect((await source.fetch(_topic)).text, startsWith('A usable intro'));
  });

  test('failures name what went wrong', () async {
    Future<WikiProblem?> problem(WikiGet get) async {
      try {
        await DeviceWikiSource(get: get).fetch(_topic);
        return null;
      } on WikiException catch (error) {
        return error.problem;
      }
    }

    expect(await problem((_) async => (429, '')), WikiProblem.busy);
    expect(await problem((_) async => (503, '')), WikiProblem.busy);
    expect(await problem((_) async => (404, '')), WikiProblem.unavailable);
    expect(await problem((_) async => (200, 'nope')), WikiProblem.unavailable);
    expect(
      await problem((_) async => throw const SocketException('down')),
      WikiProblem.offline,
    );
    expect(
      await problem((_) async => (200, _answer('Tiny.'))),
      WikiProblem.tooShort,
    );
  });
}
