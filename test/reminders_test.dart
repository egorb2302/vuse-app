import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/reminders.dart';
import 'package:vuse/ui/settings_screen.dart';

import 'memory_store.dart';
import 'return_fakes.dart';
import 'settings_nav.dart';

Future<void> openSettings(
  WidgetTester tester,
  MemoryStore store,
  FakeReminders reminders,
) async {
  tester.view.physicalSize = const Size(412, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    returnApp(ReturnHost(SettingsScreen(store: store, reminders: reminders))),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await openSection(tester, 'reminders');
}

final toggle = find.byKey(const Key('reminders-switch'));

bool isOn(WidgetTester tester) => tester.widget<SwitchListTile>(toggle).value;

void main() {
  testWidgets('reminders are off by default and nothing is asked or saved', (
    tester,
  ) async {
    final store = MemoryStore();
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    expect(find.text(en.remindersSection), findsOneWidget);
    expect(find.text(en.remindersSwitch), findsOneWidget);
    expect(find.text(en.remindersBody), findsOneWidget);
    expect(isOn(tester), isFalse);
    expect(find.byKey(const Key('reminders-time')), findsNothing);
    expect(reminders.requests, 0);
    expect(store.settings.containsKey(reminderTimeSetting), isFalse);
  });

  testWidgets('turning on asks permission and stores 18:00', (tester) async {
    final store = MemoryStore();
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(reminders.requests, 1);
    expect(isOn(tester), isTrue);
    expect(store.settings[reminderTimeSetting], '18:00');
    expect(find.text(en.remindersTime('18:00')), findsOneWidget);
    expect(find.text(en.remindersBlocked), findsNothing);
  });

  testWidgets('a refused permission keeps it off and offers settings', (
    tester,
  ) async {
    final store = MemoryStore();
    final reminders = FakeReminders()..grant = false;
    await openSettings(tester, store, reminders);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(reminders.requests, 1);
    expect(isOn(tester), isFalse);
    expect(store.settings.containsKey(reminderTimeSetting), isFalse);
    expect(find.text(en.remindersBlocked), findsOneWidget);
    await tester.tap(find.byKey(const Key('reminders-open-settings')));
    await tester.pump();
    expect(reminders.settingsOpened, 1);
  });

  testWidgets('turning off keeps the chosen time for next time', (
    tester,
  ) async {
    final store = MemoryStore();
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(isOn(tester), isFalse);
    expect(store.settings[reminderTimeSetting], '-18:00');
    expect(find.byKey(const Key('reminders-time')), findsNothing);
    expect(reminders.requests, 1);
  });

  testWidgets('a remembered time comes back when reminders are turned on', (
    tester,
  ) async {
    final store = MemoryStore();
    store.settings[reminderTimeSetting] = '-07:30';
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    expect(isOn(tester), isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.settings[reminderTimeSetting], '07:30');
    expect(find.text(en.remindersTime('07:30')), findsOneWidget);
  });

  testWidgets('the time row changes the stored time', (tester) async {
    final store = MemoryStore();
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reminders-time')));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '06');
    await tester.enterText(fields.at(1), '45');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(store.settings[reminderTimeSetting], '18:45');
    expect(find.text(en.remindersTime('18:45')), findsOneWidget);
  });

  testWidgets('cancelling the picker changes nothing', (tester) async {
    final store = MemoryStore();
    final reminders = FakeReminders();
    await openSettings(tester, store, reminders);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reminders-time')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.settings[reminderTimeSetting], '18:00');
  });

  testWidgets('a saved time shows on and a revoked permission is flagged', (
    tester,
  ) async {
    final store = MemoryStore()..settings[reminderTimeSetting] = '07:30';
    final reminders = FakeReminders()..allowed = false;
    await openSettings(tester, store, reminders);
    expect(isOn(tester), isTrue);
    expect(find.text(en.remindersTime('07:30')), findsOneWidget);
    expect(find.text(en.remindersBlocked), findsOneWidget);
    expect(reminders.requests, 0);
  });
}
