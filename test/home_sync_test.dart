import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/reminders.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';

import 'memory_store.dart';
import 'return_fakes.dart';
import 'settings_nav.dart';

LearningSession reviewing(String id, String title, DateTime day) {
  final now = DateTime.now();
  return returnSession(
    id: id,
    title: title,
  ).saveDraft('answer', now).saveWithoutCheck(now).requestReview(day, now);
}

DateTime inDays(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

class Rig {
  final store = MemoryStore();
  final reminders = FakeReminders();
  final widget = FakeWidget();

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      returnApp(
        VuseHome(
          store: store,
          reminders: reminders,
          homeWidget: widget,
          readAloud: FakeReadAloud(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reload(WidgetTester tester) async {
    await tester.tap(find.byTooltip(en.settings));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('an empty library puts the starter line on the widget', (
    tester,
  ) async {
    final rig = Rig();
    await rig.pump(tester);
    expect(rig.widget.updates, [('vuse', en.widgetNoMaterial)]);
    expect(rig.reminders.scheduled, [<ReminderItem>[]]);
    expect(rig.reminders.channels.single, en.reminderChannelName);
    expect(rig.reminders.publics.single, en.reminderPublicText);
  });

  testWidgets('the widget shows the resumable session and its step', (
    tester,
  ) async {
    final rig = Rig();
    final older = returnSession(
      id: 'old',
      title: 'Older',
      now: DateTime.now().toUtc().subtract(const Duration(days: 1)),
    );
    final newest = returnSession(id: 'new', title: 'Newest');
    rig.store.sessions['old'] = older;
    rig.store.sessions['new'] = newest;
    await rig.pump(tester);
    expect(rig.widget.updates, [('Newest', en.stageExplaining)]);
  });

  testWidgets('sessions waiting for a review are not the widget session', (
    tester,
  ) async {
    final rig = Rig();
    rig.store.sessions['r'] = reviewing('r', 'Waiting', inDays(3));
    await rig.pump(tester);
    expect(rig.widget.updates, [('vuse', en.widgetNoMaterial)]);
  });

  testWidgets('with reminders on and allowed, reviews are scheduled', (
    tester,
  ) async {
    final rig = Rig();
    rig.store.settings[reminderTimeSetting] = '18:00';
    rig.reminders.allowed = true;
    rig.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    rig.store.sessions['b'] = reviewing('b', 'Beta', inDays(2));
    rig.store.sessions['c'] = reviewing('c', 'Gamma', inDays(4));
    await rig.pump(tester);
    final items = rig.reminders.scheduled.last;
    final first = inDays(2);
    final second = inDays(4);
    expect(items, hasLength(2));
    expect(items[0].at, DateTime(first.year, first.month, first.day, 18));
    expect(items[0].title, en.reminderNotificationTitle);
    expect(
      items[0].body,
      anyOf(
        en.reminderNotificationMore('Alpha', 1),
        en.reminderNotificationMore('Beta', 1),
      ),
    );
    expect(items[1].at, DateTime(second.year, second.month, second.day, 18));
    expect(items[1].body, 'Gamma');
    expect(rig.reminders.channels.last, en.reminderChannelName);
    expect(rig.reminders.publics.last, en.reminderPublicText);
  });

  testWidgets('reminders off or not permitted schedule nothing', (
    tester,
  ) async {
    final off = Rig();
    off.reminders.allowed = true;
    off.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    await off.pump(tester);
    expect(off.reminders.scheduled, [<ReminderItem>[]]);

    final blocked = Rig();
    blocked.store.settings[reminderTimeSetting] = '18:00';
    blocked.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    await tester.pumpWidget(const SizedBox());
    await blocked.pump(tester);
    expect(blocked.reminders.scheduled, [<ReminderItem>[]]);
  });

  testWidgets('a write made on a screen above Today syncs without leaving it', (
    tester,
  ) async {
    final rig = Rig();
    rig.reminders.allowed = true;
    rig.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    await rig.pump(tester);
    expect(rig.reminders.scheduled.last, isEmpty);
    await tester.tap(find.byTooltip(en.settings));
    await tester.pumpAndSettle();
    await openSection(tester, 'reminders');
    await tester.tap(find.byKey(const Key('reminders-switch')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reminders-switch')), findsOneWidget);
    expect(rig.reminders.scheduled.last, hasLength(1));
    expect(rig.reminders.scheduled.last.single.body, 'Alpha');
  });

  testWidgets('an unchanged payload is not sent twice', (tester) async {
    final rig = Rig();
    rig.store.settings[reminderTimeSetting] = '18:00';
    rig.reminders.allowed = true;
    rig.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    await rig.pump(tester);
    expect(rig.reminders.scheduled, hasLength(1));
    expect(rig.widget.updates, hasLength(1));
    await rig.reload(tester);
    expect(rig.reminders.scheduled, hasLength(1));
    expect(rig.widget.updates, hasLength(1));
    rig.store.sessions['b'] = returnSession(id: 'b', title: 'Fresh');
    rig.store.sessions['c'] = reviewing('c', 'Gamma', inDays(5));
    await rig.reload(tester);
    expect(rig.reminders.scheduled, hasLength(2));
    expect(rig.widget.updates, hasLength(2));
    expect(rig.widget.updates.last, ('Fresh', en.stageExplaining));
  });

  testWidgets('switching reminders off in Settings clears the schedule', (
    tester,
  ) async {
    final rig = Rig();
    rig.store.settings[reminderTimeSetting] = '18:00';
    rig.reminders.allowed = true;
    rig.store.sessions['a'] = reviewing('a', 'Alpha', inDays(2));
    await rig.pump(tester);
    expect(rig.reminders.scheduled.last, hasLength(1));
    await tester.tap(find.byTooltip(en.settings));
    await tester.pumpAndSettle();
    await openSection(tester, 'reminders');
    await tester.tap(find.byKey(const Key('reminders-switch')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(rig.store.settings[reminderTimeSetting], '-18:00');
    expect(rig.reminders.scheduled.last, isEmpty);
  });
}
