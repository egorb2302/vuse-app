import 'package:flutter/services.dart';

abstract interface class HomeWidget {
  Future<void> update({required String title, required String line});
}

class NoHomeWidget implements HomeWidget {
  const NoHomeWidget();

  @override
  Future<void> update({required String title, required String line}) async {}
}

class DeviceHomeWidget implements HomeWidget {
  const DeviceHomeWidget();

  static const _channel = MethodChannel('dev.vuse.vuse/widget');

  @override
  Future<void> update({required String title, required String line}) async {
    try {
      await _channel.invokeMethod<void>('update', {
        'title': title,
        'line': line,
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
