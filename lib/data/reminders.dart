import 'package:flutter/services.dart';

import '../domain/learning_session.dart';

const reminderTimeSetting = 'reminderTime';
const reminderMaxItems = 20;

class ReminderItem {
  const ReminderItem({
    required this.at,
    required this.title,
    required this.body,
  });
  final DateTime at;
  final String title;
  final String body;

  Map<String, Object?> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'title': title,
    'body': body,
  };
}

class ReminderMoment {
  const ReminderMoment(this.at, this.titles);
  final DateTime at;
  final List<String> titles;
}

int? parseReminderTime(String? value) {
  final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value ?? '');
  if (match == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2)!);
  if (hours > 23 || minutes > 59) return null;
  return hours * 60 + minutes;
}

String formatReminderTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

List<ReminderMoment> reminderPlan(
  List<LearningSession> sessions, {
  required DateTime now,
  required int minutes,
}) {
  final grouped = <DateTime, List<String>>{};
  for (final session in sessions) {
    final review = session.reviewAt?.toLocal();
    if (review == null ||
        session.isArchived ||
        session.stage != SessionStage.reviewDue) {
      continue;
    }
    var at = DateTime(
      review.year,
      review.month,
      review.day,
      minutes ~/ 60,
      minutes % 60,
    );
    if (at.isBefore(review)) at = review;
    at = DateTime(at.year, at.month, at.day, at.hour, at.minute);
    if (!at.isAfter(now)) continue;
    grouped.putIfAbsent(at, () => []).add(session.title);
  }
  final keys = grouped.keys.toList()..sort();
  return [
    for (final key in keys.take(reminderMaxItems))
      ReminderMoment(key, grouped[key]!),
  ];
}

abstract interface class Reminders {
  Future<bool> permitted();
  Future<bool> requestPermission();
  Future<void> openSettings();
  Future<void> schedule(
    List<ReminderItem> items, {
    required String channelName,
    required String publicText,
  });
}

class NoReminders implements Reminders {
  const NoReminders();

  @override
  Future<bool> permitted() async => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> schedule(
    List<ReminderItem> items, {
    required String channelName,
    required String publicText,
  }) async {}
}

class DeviceReminders implements Reminders {
  const DeviceReminders();

  static const _channel = MethodChannel('dev.vuse.vuse/reminders');

  @override
  Future<bool> permitted() async {
    try {
      return await _channel.invokeMethod<bool>('permitted') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('settings');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> schedule(
    List<ReminderItem> items, {
    required String channelName,
    required String publicText,
  }) async {
    try {
      await _channel.invokeMethod<void>('schedule', {
        'items': [for (final item in items) item.toJson()],
        'channelName': channelName,
        'publicText': publicText,
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
