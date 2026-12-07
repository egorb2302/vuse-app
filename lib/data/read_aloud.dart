import 'package:flutter/services.dart';

import 'speech.dart';

const readAloudChunk = 3000;

enum ReadAloudOutcome { done, stopped, noVoice, unavailable }

String guessSpeechLanguage(String text, String appLanguage) {
  final counts = <String, int>{};
  for (final rune in text.runes) {
    final script = switch (rune) {
      >= 0x0400 && <= 0x04FF => 'ru',
      >= 0x0600 && <= 0x06FF => 'ar',
      >= 0x0900 && <= 0x097F => 'hi',
      >= 0x3040 && <= 0x30FF => 'ja',
      >= 0x4E00 && <= 0x9FFF => 'han',
      >= 0x41 && <= 0x5A ||
      >= 0x61 && <= 0x7A ||
      >= 0xC0 && <= 0x24F => 'latin',
      _ => null,
    };
    if (script != null) counts[script] = (counts[script] ?? 0) + 1;
  }
  if (counts.isEmpty) return appLanguage;
  final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  if (top == 'han') return (counts['ja'] ?? 0) > 0 ? 'ja' : 'zh';
  if (top == 'latin') {
    return const {'en', 'es', 'pt', 'fr', 'de'}.contains(appLanguage)
        ? appLanguage
        : 'en';
  }
  return top;
}

List<String> speechChunks(String text, {int max = readAloudChunk}) {
  final chunks = <String>[];
  var rest = text.trim();
  while (rest.length > max) {
    var cut = -1;
    for (final mark in const [
      '\n',
      '. ',
      '! ',
      '? ',
      '。',
      '؟ ',
      '। ',
      ', ',
      ' ',
    ]) {
      final at = rest.lastIndexOf(mark, max - mark.length);
      if (at > max ~/ 2) {
        cut = at + mark.length;
        break;
      }
    }
    if (cut <= 0) cut = max;
    if (cut < rest.length &&
        rest.codeUnitAt(cut - 1) >= 0xD800 &&
        rest.codeUnitAt(cut - 1) <= 0xDBFF) {
      cut -= 1;
    }
    final piece = rest.substring(0, cut).trim();
    if (piece.isNotEmpty) chunks.add(piece);
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) chunks.add(rest);
  return chunks;
}

abstract interface class ReadAloud {
  Future<ReadAloudOutcome> speak(String text, String language);
  Future<void> stop();
}

class NoReadAloud implements ReadAloud {
  const NoReadAloud();

  @override
  Future<ReadAloudOutcome> speak(String text, String language) async =>
      ReadAloudOutcome.unavailable;

  @override
  Future<void> stop() async {}
}

class DeviceReadAloud implements ReadAloud {
  const DeviceReadAloud();

  static const _channel = MethodChannel('dev.vuse.vuse/read_aloud');

  @override
  Future<ReadAloudOutcome> speak(String text, String language) async {
    final chunks = speechChunks(text);
    if (chunks.isEmpty) return ReadAloudOutcome.done;
    try {
      final outcome = await _channel.invokeMethod<String>('speak', {
        'chunks': chunks,
        'language': speechLocales[language] ?? speechLocales['en']!,
      });
      return switch (outcome) {
        'done' => ReadAloudOutcome.done,
        'stopped' => ReadAloudOutcome.stopped,
        'no_voice' => ReadAloudOutcome.noVoice,
        _ => ReadAloudOutcome.unavailable,
      };
    } on PlatformException {
      return ReadAloudOutcome.unavailable;
    } on MissingPluginException {
      return ReadAloudOutcome.unavailable;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
