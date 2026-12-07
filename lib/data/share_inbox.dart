import 'dart:async';

import 'package:flutter/services.dart';

class SharedText {
  const SharedText({required this.text, this.subject = ''});
  final String text;
  final String subject;
}

abstract interface class ShareInbox {
  Future<SharedText?> take();
  Stream<SharedText> get incoming;
}

class NoShareInbox implements ShareInbox {
  const NoShareInbox();

  @override
  Future<SharedText?> take() async => null;

  @override
  Stream<SharedText> get incoming => const Stream.empty();
}

class DeviceShareInbox implements ShareInbox {
  DeviceShareInbox({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('dev.vuse.vuse/share') {
    _channel.setMethodCallHandler(_handle);
  }

  final MethodChannel _channel;
  final _incoming = StreamController<SharedText>.broadcast();

  @override
  Stream<SharedText> get incoming => _incoming.stream;

  @override
  Future<SharedText?> take() async {
    try {
      return _decode(await _channel.invokeMethod<Object?>('take'));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method != 'shared') throw MissingPluginException();
    if (!_incoming.hasListener) throw PlatformException(code: 'not_ready');
    final item = _decode(call.arguments);
    if (item != null) _incoming.add(item);
    return null;
  }

  static SharedText? _decode(Object? value) {
    if (value is! Map) return null;
    final text = value['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final subject = value['subject'];
    return SharedText(
      text: text.trim(),
      subject: subject is String ? subject.trim() : '',
    );
  }
}
