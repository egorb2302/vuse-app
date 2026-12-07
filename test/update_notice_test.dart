import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/data/links.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/settings_screen.dart';

import 'memory_store.dart';

const goodUrl =
    'https://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk';
final en = lookupAppLocalizations(const Locale('en'));

class RecordingLinks implements Links {
  final opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}

String health(Object? latest, Object? url) => jsonEncode({
  'ok': true,
  'app': {'latestVersion': latest, 'downloadUrl': url},
});

Widget app(Widget home, {String language = 'en', double scale = 1}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

Future<List<String>> open(
  WidgetTester tester,
  Future<String?> Function(String base) fetch, {
  RecordingLinks? links,
  String language = 'en',
  double scale = 1,
  MemoryStore? store,
}) async {
  final bases = <String>[];
  await tester.pumpWidget(
    app(
      SettingsScreen(
        store: store ?? MemoryStore(),
        googleClient: '',
        links: links ?? RecordingLinks(),
        healthFetch: (base) {
          bases.add(base);
          return fetch(base);
        },
      ),
      language: language,
      scale: scale,
    ),
  );
  await tester.pumpAndSettle();
  return bases;
}

void main() {
  testWidgets('a newer version shows the notice with its version', (
    tester,
  ) async {
    await open(tester, (_) async => health('99.0.0', goodUrl));
    expect(find.byKey(const Key('update-notice')), findsOneWidget);
    expect(find.text(en.updateTitle), findsOneWidget);
    expect(find.text('vuse 99.0.0 is ready to download.'), findsOneWidget);
    expect(find.text(en.updateDownload), findsOneWidget);
    expect(en.updateTitle, 'Update available');
    expect(en.updateDownload, 'Download');
  });

  testWidgets('the health address is the saved service address, once', (
    tester,
  ) async {
    final store = MemoryStore()
      ..settings['apiBase'] = 'https://saved.vuse.test';
    final bases = await open(tester, (_) async => null, store: store);
    expect(bases, ['https://saved.vuse.test']);
  });

  for (final entry in {
    'equal version': health(appVersion, goodUrl),
    'older version': health('0.9.0', goodUrl),
    'malformed version': health('latest', goodUrl),
    'prerelease version': health('0.11.0-beta', goodUrl),
    'missing app': jsonEncode({'ok': true}),
    'missing url': health('0.11.0', null),
    'foreign host': health(
      '0.11.0',
      'https://evil.example/egorb2302/vuse-releases/x',
    ),
    'foreign repository': health(
      '0.11.0',
      'https://github.com/egorb2302/vuse/releases/latest/download/vuse.apk',
    ),
    'plain http': health(
      '0.11.0',
      'http://github.com/egorb2302/vuse-releases/x',
    ),
    'malformed json': '{"app":',
    'not an object': '[1,2]',
  }.entries) {
    testWidgets('no notice for ${entry.key}', (tester) async {
      await open(tester, (_) async => entry.value);
      expect(find.byKey(const Key('update-notice')), findsNothing);
      expect(find.text(en.updateTitle), findsNothing);
      expect(find.text(en.settings), findsOneWidget);
    });
  }

  testWidgets('no notice and no crash when the fetch fails or finds nothing', (
    tester,
  ) async {
    await open(tester, (_) async => throw StateError('offline'));
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(tester.takeException(), isNull);
    await open(tester, (_) async => null);
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(find.text(en.settings), findsOneWidget);
  });

  testWidgets('Download opens the validated link through the link opener', (
    tester,
  ) async {
    final links = RecordingLinks();
    await open(tester, (_) async => health('99.0.0', goodUrl), links: links);
    await tester.tap(find.byKey(const Key('update-download')));
    await tester.pump();
    expect(links.opened, [goodUrl]);
  });

  testWidgets('the button is at least 48dp tall and labelled at large text', (
    tester,
  ) async {
    await open(tester, (_) async => health('99.0.0', goodUrl), scale: 2);
    final size = tester.getSize(find.byKey(const Key('update-download')));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.byKey(const Key('update-download'))),
      matchesSemantics(
        label: en.updateDownload,
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notice is translated and lays out right to left', (
    tester,
  ) async {
    await open(tester, (_) async => health('99.0.0', goodUrl), language: 'ar');
    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(find.text(ar.updateTitle), findsOneWidget);
    expect(find.text(ar.updateBody('99.0.0')), findsOneWidget);
    expect(find.text(ar.updateDownload), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('model_unavailable reads as a busy service like the older code', () {
    for (final code in [
      'model_unavailable',
      'free_model_unavailable',
      'provider_busy',
    ]) {
      expect(
        assessmentMessage(en, AssessmentFailure(code)),
        en.errorBusy,
        reason: code,
      );
    }
    expect(
      assessmentMessage(en, const AssessmentFailure('quota_exhausted')),
      en.errorQuota,
    );
  });

  test('the checking copy no longer claims the service is free', () {
    expect(
      en.errorBusy,
      'The AI service is busy. Your answer is saved. Try again in a little while.',
    );
    expect(
      en.errorQuota,
      "Today's checking limit has been reached. Your answer is saved. Try again later.",
    );
    expect(
      en.aiBody,
      'Checks use an AI model through a vuse service. A check sends the current passage, question and answer. Daily checks are limited; reading and writing still work offline.',
    );
  });
}
