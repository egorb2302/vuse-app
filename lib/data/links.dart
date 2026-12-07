import 'package:flutter/services.dart';

const sourceUrlMaxLength = 2048;

String? validWebLink(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty || text.length > sourceUrlMaxLength) return null;
  if (RegExp(r'\s').hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  return text;
}

abstract interface class Links {
  Future<bool> open(String url);
}

class DeviceLinks implements Links {
  const DeviceLinks();

  static const _channel = MethodChannel('dev.vuse.vuse/links');

  @override
  Future<bool> open(String url) async {
    if (validWebLink(url) == null) return false;
    try {
      return await _channel.invokeMethod<bool>('open', {'url': url}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
