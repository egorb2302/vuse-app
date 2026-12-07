import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

const wikiCatalogAsset = 'assets/catalog/wikipedia.json';
const wikiCategories = [
  'people',
  'history',
  'geography',
  'arts',
  'life',
  'philosophy',
  'society',
  'health',
  'science',
  'technology',
  'mathematics',
];
const wikiSourceMax = 12000;
const wikiSourceMin = 200;
const _wikiAgent =
    'vuse/0.14 (https://vuse-app.pages.dev; Android app) dart-io';
const _maxResponseBytes = 2 * 1024 * 1024;

class WikiTopic {
  const WikiTopic({
    required this.id,
    required this.category,
    required this.language,
    required this.title,
  });
  final String id;
  final String category;
  final String language;
  final String title;

  String get displayTitle {
    final match = RegExp(r'^(.+?)\s+\([^()]*\)$').firstMatch(title);
    return match == null ? title : match.group(1)!;
  }

  String get url =>
      'https://$language.wikipedia.org/wiki/'
      '${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
}

final Map<String, List<WikiTopic>> _catalogCache = {};
String? _catalogRaw;

List<WikiTopic> parseWikiCatalog(String raw, String language) {
  final data = jsonDecode(raw);
  if (data is! Map || data['topics'] is! List) return const [];
  final languages = data['languages'];
  final lang = languages is List && languages.contains(language)
      ? language
      : 'en';
  return [
    for (final entry in data['topics'] as List)
      if (entry is Map &&
          entry['id'] is String &&
          wikiCategories.contains(entry['c']) &&
          entry['t'] is Map &&
          (entry['t'] as Map)[lang] is String)
        WikiTopic(
          id: entry['id'] as String,
          category: entry['c'] as String,
          language: lang,
          title: (entry['t'] as Map)[lang] as String,
        ),
  ];
}

Future<List<WikiTopic>> loadWikiCatalog(
  String language, {
  AssetBundle? bundle,
}) async {
  final cached = _catalogCache[language];
  if (cached != null) return cached;
  final raw = _catalogRaw ??= await (bundle ?? rootBundle).loadString(
    wikiCatalogAsset,
  );
  return _catalogCache[language] = parseWikiCatalog(raw, language);
}

enum WikiProblem { offline, busy, unavailable, tooShort }

class WikiException implements Exception {
  const WikiException(this.problem);
  final WikiProblem problem;
}

class WikiArticle {
  const WikiArticle({required this.text});
  final String text;
}

abstract interface class WikiSource {
  Future<WikiArticle> fetch(WikiTopic topic);
}

typedef WikiGet = Future<(int, String)> Function(Uri uri);

String cleanWikiText(String raw) {
  final lines = <String>[];
  for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
    final text = line
        .replaceAll(RegExp(r'\(\s*[;,]?\s*\)'), '')
        .replaceAll(RegExp(r'\(\s*[;,]\s*'), '(')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAllMapped(RegExp(r' ([,.])'), (m) => m.group(1)!)
        .trim();
    if (RegExp(r'^=+.*=+$').hasMatch(text)) {
      if (lines.isNotEmpty && lines.last.isNotEmpty) lines.add('');
      continue;
    }
    if (text.isEmpty && (lines.isEmpty || lines.last.isEmpty)) continue;
    lines.add(text);
  }
  return lines.join('\n').trim();
}

String boundWikiText(String text, int limit) {
  if (text.length <= limit) return text;
  final paragraphs = text.split('\n\n');
  final kept = <String>[];
  var length = 0;
  for (final paragraph in paragraphs) {
    final next = length + (kept.isEmpty ? 0 : 2) + paragraph.length;
    if (next > limit) break;
    kept.add(paragraph);
    length = next;
  }
  if (kept.isNotEmpty) return kept.join('\n\n');
  final cut = text.substring(0, limit);
  final stop = cut.lastIndexOf(RegExp(r'[.!?。！？]\s'));
  return stop > limit ~/ 2 ? cut.substring(0, stop + 1) : cut;
}

String extendedWikiText(String full, {int target = 3000}) {
  final paragraphs = cleanWikiText(full).split('\n\n');
  final kept = <String>[];
  var length = 0;
  for (final paragraph in paragraphs) {
    kept.add(paragraph);
    length += paragraph.length + 2;
    if (length >= target) break;
  }
  return kept.join('\n\n');
}

class DeviceWikiSource implements WikiSource {
  const DeviceWikiSource({this.get = _httpGet});

  final WikiGet get;

  Uri _uri(WikiTopic topic, {required bool intro}) =>
      Uri.https('${topic.language}.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'prop': 'extracts',
        'explaintext': '1',
        if (intro) 'exintro': '1',
        'redirects': '1',
        'format': 'json',
        'formatversion': '2',
        'titles': topic.title,
        if (topic.language == 'zh') 'variant': 'zh-cn',
      });

  Future<String> _extract(Uri uri) async {
    final int status;
    final String body;
    try {
      (status, body) = await get(uri);
    } on SocketException {
      throw const WikiException(WikiProblem.offline);
    } on TimeoutException {
      throw const WikiException(WikiProblem.offline);
    } on HandshakeException {
      throw const WikiException(WikiProblem.offline);
    } on HttpException {
      throw const WikiException(WikiProblem.unavailable);
    }
    if (status == 429 || status == 503) {
      throw const WikiException(WikiProblem.busy);
    }
    if (status != 200) throw const WikiException(WikiProblem.unavailable);
    try {
      final data = jsonDecode(body);
      final pages = data['query']['pages'] as List;
      final extract = pages.isEmpty ? null : pages.first['extract'];
      return extract is String ? extract : '';
    } catch (_) {
      throw const WikiException(WikiProblem.unavailable);
    }
  }

  @override
  Future<WikiArticle> fetch(WikiTopic topic) async {
    var text = cleanWikiText(await _extract(_uri(topic, intro: true)));
    if (text.length < 1200) {
      try {
        final full = extendedWikiText(
          await _extract(_uri(topic, intro: false)),
        );
        if (full.length > text.length) text = full;
      } on WikiException {
        if (text.length < wikiSourceMin) rethrow;
      }
    }
    text = boundWikiText(text, wikiSourceMax);
    if (text.length < wikiSourceMin) {
      throw const WikiException(WikiProblem.tooShort);
    }
    return WikiArticle(text: text);
  }
}

Future<(int, String)> _httpGet(Uri uri) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = _wikiAgent;
  try {
    return await (() async {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > _maxResponseBytes) {
          throw const HttpException('too large');
        }
      }
      return (response.statusCode, utf8.decode(bytes, allowMalformed: true));
    })().timeout(const Duration(seconds: 20));
  } finally {
    client.close(force: true);
  }
}
