import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/ui/settings_screen.dart';

void main() {
  test('appVersion matches the pubspec version', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('version:'));
    final version = line.substring('version:'.length).trim().split('+').first;
    expect(appVersion, version);
  });
}
