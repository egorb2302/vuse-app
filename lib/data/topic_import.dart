import 'dart:convert';

import 'links.dart';
import 'session_store.dart';
import 'text_import.dart';

const importedTopicsSetting = 'importedTopics';
const importedTopicsMax = 300;
const importedTitleMax = 80;
const importedTextMin = 30;
const importedTextMax = 12000;
const importedQuestionMax = 300;
const importedCategoryMax = 40;

class ImportedTopic {
  const ImportedTopic({
    required this.title,
    required this.text,
    this.question = '',
    this.category = '',
    this.url = '',
  });
  final String title;
  final String text;
  final String question;
  final String category;
  final String url;

  String get key => '$title\u0000$text';

  Map<String, Object?> toJson() => {
    'title': title,
    'text': text,
    if (question.isNotEmpty) 'question': question,
    if (category.isNotEmpty) 'category': category,
    if (url.isNotEmpty) 'url': url,
  };
}

class TopicImportResult {
  const TopicImportResult(this.topics, this.skipped);
  final List<ImportedTopic> topics;
  final int skipped;
}

String _bound(String text, int limit) {
  if (text.length <= limit) return text;
  var end = limit;
  final last = text.codeUnitAt(end - 1);
  if (last >= 0xd800 && last <= 0xdbff) end--;
  return text.substring(0, end);
}

String _oneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

ImportedTopic? _topic({
  required String title,
  required String text,
  String question = '',
  String category = '',
  String url = '',
}) {
  final cleanTitle = _bound(_oneLine(title), importedTitleMax);
  final cleanText = text.trim();
  if (cleanTitle.isEmpty || cleanText.length < importedTextMin) return null;
  return ImportedTopic(
    title: cleanTitle,
    text: _bound(cleanText, importedTextMax),
    question: _bound(_oneLine(question), importedQuestionMax),
    category: _bound(_oneLine(category), importedCategoryMax),
    url: validWebLink(url) ?? '',
  );
}

Object? _field(Map<dynamic, dynamic> map, List<String> names) {
  for (final name in names) {
    final value = map[name];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return null;
}

TopicImportResult _fromJson(Object? data) {
  final list = data is List
      ? data
      : data is Map && data['topics'] is List
      ? data['topics'] as List
      : null;
  if (list == null) return const TopicImportResult([], 0);
  final topics = <ImportedTopic>[];
  var skipped = 0;
  for (final entry in list) {
    final topic = entry is Map
        ? _topic(
            title: (_field(entry, ['title', 'name']) ?? '') as String,
            text:
                (_field(entry, ['text', 'source', 'content', 'body']) ?? '')
                    as String,
            question: (_field(entry, ['question']) ?? '') as String,
            category: (_field(entry, ['category', 'group']) ?? '') as String,
            url: (_field(entry, ['url', 'link']) ?? '') as String,
          )
        : null;
    if (topic == null) {
      skipped++;
    } else {
      topics.add(topic);
    }
  }
  return TopicImportResult(topics, skipped);
}

final _heading = RegExp(r'^(#{1,6})\s+(.+?)\s*#*\s*$');

TopicImportResult _fromMarkdown(
  String text,
  String fallbackTitle, {
  required List<String> questionKeys,
  required List<String> linkKeys,
}) {
  final lines = text.split('\n');
  final levels = <int>{
    for (final line in lines)
      if (_heading.firstMatch(line) case final m?) m.group(1)!.length,
  }.toList()..sort();
  final nested = levels.length >= 2 && levels[1] == levels[0] + 1;
  final categoryLevel = nested ? levels[0] : null;
  final topicLevel = levels.isEmpty
      ? null
      : nested
      ? levels[1]
      : levels[0];

  final keyPattern = RegExp(
    r'^\s*(' +
        [...questionKeys, ...linkKeys].map(RegExp.escape).join('|') +
        r')\s*[:：]\s*(.+)$',
    caseSensitive: false,
  );
  final questionSet = questionKeys.map((k) => k.toLowerCase()).toSet();

  final topics = <ImportedTopic>[];
  var skipped = 0;
  var category = '';
  String? title = topicLevel == null ? fallbackTitle : null;
  final body = <String>[];
  var question = '';
  var url = '';

  void flush() {
    final current = title;
    if (current == null) return;
    final topic = _topic(
      title: current,
      text: body.join('\n'),
      question: question,
      category: category,
      url: url,
    );
    if (topic == null) {
      skipped++;
    } else {
      topics.add(topic);
    }
  }

  for (final line in lines) {
    final heading = _heading.firstMatch(line);
    final level = heading?.group(1)!.length;
    if (heading != null && (level == topicLevel || level == categoryLevel)) {
      flush();
      body.clear();
      question = '';
      url = '';
      if (level == categoryLevel) {
        category = heading.group(2)!;
        title = null;
      } else {
        title = heading.group(2)!;
      }
      continue;
    }
    if (title == null) continue;
    final key = keyPattern.firstMatch(line);
    if (key != null) {
      if (questionSet.contains(key.group(1)!.toLowerCase())) {
        question = key.group(2)!;
      } else {
        url = key.group(2)!.trim();
      }
      continue;
    }
    body.add(line);
  }
  flush();
  return TopicImportResult(topics, skipped);
}

TopicImportResult parseTopicFile(
  ImportedText file, {
  List<String> questionKeys = const [],
  List<String> linkKeys = const [],
}) {
  final trimmed = file.text.trimLeft();
  final isJson =
      file.name.toLowerCase().endsWith('.json') ||
      (!isTextFileName(file.name) &&
          (trimmed.startsWith('[') || trimmed.startsWith('{')));
  TopicImportResult result;
  if (isJson) {
    try {
      result = _fromJson(jsonDecode(file.text));
    } on FormatException {
      result = const TopicImportResult([], 0);
    }
  } else {
    result = _fromMarkdown(
      file.text,
      file.titleFromName,
      questionKeys: {'question', 'q', ...questionKeys}.toList(),
      linkKeys: {'source', 'link', 'url', ...linkKeys}.toList(),
    );
  }
  if (result.topics.length <= importedTopicsMax) return result;
  return TopicImportResult(
    result.topics.take(importedTopicsMax).toList(),
    result.skipped + result.topics.length - importedTopicsMax,
  );
}

List<ImportedTopic> importedTopicsFromJson(Object? data) =>
    _fromJson(data).topics.take(importedTopicsMax).toList();

int newImportedTopics(
  List<ImportedTopic> existing,
  List<ImportedTopic> incoming,
) => mergeImportedTopics(existing, incoming).length - existing.length;

List<ImportedTopic> decodeImportedTopics(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    return _fromJson(jsonDecode(raw)).topics;
  } on FormatException {
    return const [];
  }
}

String encodeImportedTopics(List<ImportedTopic> topics) =>
    jsonEncode({'v': 1, 'topics': topics.map((t) => t.toJson()).toList()});

List<ImportedTopic> mergeImportedTopics(
  List<ImportedTopic> existing,
  List<ImportedTopic> added,
) {
  final keys = existing.map((t) => t.key).toSet();
  final merged = [...existing];
  for (final topic in added) {
    if (merged.length >= importedTopicsMax) break;
    if (keys.add(topic.key)) merged.add(topic);
  }
  return merged;
}

Future<List<ImportedTopic>> loadImportedTopics(SessionRepository store) async =>
    decodeImportedTopics(await store.setting(importedTopicsSetting));

Future<void> saveImportedTopics(
  SessionRepository store,
  List<ImportedTopic> topics,
) => store.saveSetting(importedTopicsSetting, encodeImportedTopics(topics));
