import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/text_import.dart';
import 'package:vuse/data/topic_import.dart';

const _body = 'Plants use light to turn water and carbon dioxide into sugar.';

TopicImportResult parse(
  String text, {
  String name = 'topics.md',
  List<String> questionKeys = const [],
  List<String> linkKeys = const [],
}) => parseTopicFile(
  ImportedText(name: name, text: text),
  questionKeys: questionKeys,
  linkKeys: linkKeys,
);

void main() {
  test('one heading level makes one topic per heading', () {
    final result = parse('Intro ignored\n# First\n$_body\n# Second\n$_body\n');
    expect(result.topics.map((t) => t.title), ['First', 'Second']);
    expect(result.topics.first.text, _body);
    expect(result.topics.first.category, '');
    expect(result.skipped, 0);
  });

  test('# groups the ## topics under it, deeper headings stay text', () {
    final result = parse(
      '# Biology\n## Photosynthesis\n$_body\n### Detail\nMore text.\n'
      '# Physics\n## Orbit\n$_body\n',
    );
    expect(result.topics.map((t) => (t.category, t.title)), [
      ('Biology', 'Photosynthesis'),
      ('Physics', 'Orbit'),
    ]);
    expect(result.topics.first.text, '$_body\n### Detail\nMore text.');
  });

  test('# and ### are not nested levels, so # stays the topic', () {
    final result = parse('# Topic\n$_body\n### Part\nMore text here.\n');
    expect(result.topics.map((t) => t.title), ['Topic']);
    expect(result.topics.single.category, '');
  });

  test(
    'question and source lines are read in English and the app language',
    () {
      final result = parse(
        '## A\n$_body\nQuestion: Where does oxygen come from?\n'
        'Source: https://example.org/a\n'
        '## B\n$_body\nВопрос: Откуда кислород?\nИсточник: not a link\n'
        '## C\n$_body\n问题：氧气从哪里来？\n',
        questionKeys: const ['Вопрос', '问题'],
        linkKeys: const ['Источник'],
      );
      expect(result.topics[0].question, 'Where does oxygen come from?');
      expect(result.topics[0].url, 'https://example.org/a');
      expect(result.topics[0].text, _body);
      expect(result.topics[1].question, 'Откуда кислород?');
      expect(result.topics[1].url, '');
      expect(result.topics[2].question, '氧气从哪里来？');
    },
  );

  test('topics without a title or with too little text are skipped', () {
    final result = parse('# Short\nToo short.\n# Good\n$_body\n');
    expect(result.topics.map((t) => t.title), ['Good']);
    expect(result.skipped, 1);
  });

  test('a Markdown file that starts with a link is still Markdown', () {
    final result = parse('[Course](https://example.org)\n# Topic\n$_body\n');
    expect(result.topics.single.title, 'Topic');
  });

  test('a file without headings is one topic named after the file', () {
    final result = parse(_body, name: 'Photosynthesis notes.txt');
    expect(result.topics.single.title, 'Photosynthesis notes');
    expect(result.topics.single.text, _body);
  });

  test('JSON lists and topic objects are read, bad entries skipped', () {
    final list = parse(
      jsonEncode([
        {'title': 'A', 'text': _body, 'question': 'Why?', 'category': 'Bio'},
        {'title': '', 'text': _body},
        'nonsense',
        {'name': 'B', 'content': _body, 'link': 'https://example.org/b'},
      ]),
      name: 'topics.json',
    );
    expect(list.topics.map((t) => t.title), ['A', 'B']);
    expect(list.topics.first.question, 'Why?');
    expect(list.topics.first.category, 'Bio');
    expect(list.topics.last.url, 'https://example.org/b');
    expect(list.skipped, 2);

    final object = parse(
      jsonEncode({
        'topics': [
          {'title': 'C', 'source': _body},
        ],
      }),
      name: 'export',
    );
    expect(object.topics.single.title, 'C');
    expect(parse('{ broken', name: 'x.json').topics, isEmpty);
  });

  test('long fields are bounded and the import stops at the cap', () {
    final long = parse('# ${'T' * 200}\n${'x' * 20000}\n');
    expect(long.topics.single.title.length, importedTitleMax);
    expect(long.topics.single.text.length, importedTextMax);

    final many = parse(
      [for (var i = 0; i < importedTopicsMax + 5; i++) '# T$i\n$_body']
          .join('\n'),
    );
    expect(many.topics, hasLength(importedTopicsMax));
    expect(many.skipped, 5);
  });

  test('merge keeps order, drops duplicates and respects the cap', () {
    const a = ImportedTopic(title: 'A', text: _body);
    const b = ImportedTopic(title: 'B', text: _body);
    expect(mergeImportedTopics([a], [a, b]).map((t) => t.title), ['A', 'B']);
    final full = [
      for (var i = 0; i < importedTopicsMax; i++)
        ImportedTopic(title: 'T$i', text: _body),
    ];
    expect(mergeImportedTopics(full, [b]), hasLength(importedTopicsMax));
  });

  test('stored topics round-trip and bad storage reads as empty', () {
    const topic = ImportedTopic(
      title: 'A',
      text: _body,
      question: 'Why?',
      category: 'Bio',
      url: 'https://example.org/a',
    );
    final back = decodeImportedTopics(encodeImportedTopics([topic])).single;
    expect(back.toJson(), topic.toJson());
    expect(decodeImportedTopics(null), isEmpty);
    expect(decodeImportedTopics('not json'), isEmpty);
  });
}
