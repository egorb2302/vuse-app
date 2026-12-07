import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openSection(WidgetTester tester, String section) async {
  final row = find.byKey(Key('section-$section'));
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

Future<void> leaveSection(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
