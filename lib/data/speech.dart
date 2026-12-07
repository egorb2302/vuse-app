import 'package:flutter/services.dart';

const speechLocales = <String, String>{
  'en': 'en-US',
  'ru': 'ru-RU',
  'es': 'es-ES',
  'pt': 'pt-BR',
  'fr': 'fr-FR',
  'de': 'de-DE',
  'zh': 'zh-CN',
  'ja': 'ja-JP',
  'hi': 'hi-IN',
  'ar': 'ar-SA',
};

enum SpeechEventType { listening, partial, result, stopped, error, level }

class SpeechEvent {
  const SpeechEvent(
    this.type, {
    this.text = '',
    this.code = '',
    this.level = 0,
  });
  final SpeechEventType type;
  final String text;
  final String code;
  final double level;
}

const quietRmsDb = -2.0;
const loudRmsDb = 10.0;

double speechLevel(num rmsDb) {
  final value = (rmsDb - quietRmsDb) / (loudRmsDb - quietRmsDb);
  return value.isNaN ? 0 : value.clamp(0.0, 1.0).toDouble();
}

abstract interface class SpeechInput {
  Future<bool> available();
  Stream<SpeechEvent> get events;
  Future<void> start(String language);
  Future<void> stop();
  Future<void> openSettings();
}

class DeviceSpeechInput implements SpeechInput {
  const DeviceSpeechInput();

  static const _methods = MethodChannel('dev.vuse.vuse/speech');
  static const _events = EventChannel('dev.vuse.vuse/speech/events');

  @override
  Future<bool> available() async {
    try {
      return await _methods.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Stream<SpeechEvent> get events =>
      _events.receiveBroadcastStream().map(parseSpeechEvent);

  @override
  Future<void> start(String language) => _methods.invokeMethod<void>('start', {
    'language': speechLocales[language] ?? speechLocales['en']!,
  });

  @override
  Future<void> stop() => _methods.invokeMethod<void>('stop');

  @override
  Future<void> openSettings() => _methods.invokeMethod<void>('settings');
}

SpeechEvent parseSpeechEvent(Object? value) {
  final map = value is Map ? value : const {};
  final text = map['text'] is String ? map['text'] as String : '';
  final code = map['code'] is String ? map['code'] as String : 'failed';
  return switch (map['type']) {
    'listening' => const SpeechEvent(SpeechEventType.listening),
    'partial' => SpeechEvent(SpeechEventType.partial, text: text),
    'final' => SpeechEvent(SpeechEventType.result, text: text),
    'stopped' => const SpeechEvent(SpeechEventType.stopped),
    'level' => SpeechEvent(
      SpeechEventType.level,
      level: map['rms'] is num ? speechLevel(map['rms'] as num) : 0,
    ),
    _ => SpeechEvent(SpeechEventType.error, code: code),
  };
}
