import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/account.dart';
import 'package:vuse/data/backup.dart';
import 'package:vuse/data/backup_source.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/components.dart';
import 'package:vuse/ui/google_logo.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/settings_screen.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';
import 'settings_nav.dart';

final en = lookupAppLocalizations(const Locale('en'));

const client =
    '123456789012-abcdefghijklmnopqrstuvwxyz012345.apps.googleusercontent.com';

class _ThemeFailingStore extends MemoryStore {
  @override
  Future<void> saveSetting(String key, String value) async {
    if (key == themeSetting) throw StateError('disk unavailable');
    await super.saveSetting(key, value);
  }
}

class _FakeSource implements BackupSource {
  _FakeSource(this.backup);
  final Backup backup;

  @override
  Future<Backup?> choose() async => backup;
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget app(Widget home, {ValueNotifier<ThemeMode>? mode}) => VuseApp(
  language: ValueNotifier(const Locale('en')),
  theme: vuseTheme(Brightness.light),
  darkTheme: vuseTheme(Brightness.dark),
  themeMode: mode,
  home: home,
);

Widget plainApp(Widget home) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);

SettingsScreen screen(
  MemoryStore store, {
  BackupSource source = const DeviceBackupSource(),
  bool canShowHistory = false,
}) => SettingsScreen(
  store: store,
  googleClient: client,
  backupSource: source,
  canShowHistory: canShowHistory,
  healthFetch: (_) async => null,
);

Brightness brightnessOf(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(SettingsScreen, skipOffstage: false)))
        .brightness;

void main() {
  group('Settings root', () {
    testWidgets('shows the account card and the five section rows only', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account-sign-in')), findsOneWidget);
      expect(find.text(en.accountSignIn), findsOneWidget);
      for (final key in ['appearance', 'reminders', 'backup', 'ai', 'about']) {
        expect(find.byKey(Key('section-$key')), findsOneWidget, reason: key);
      }
      expect(find.text(en.appearanceSection), findsOneWidget);
      expect(find.text(en.remindersSection), findsOneWidget);
      expect(find.text(en.settingsBackupSection), findsOneWidget);
      expect(find.text(en.aiSection), findsOneWidget);
      expect(find.text(en.aboutSection), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('delete-all')), findsNothing);
      expect(find.byKey(const Key('reminders-switch')), findsNothing);
      expect(find.text(en.versionLabel(appVersion)), findsOneWidget);
    });

    testWidgets('the sign-in button carries the Google logo', (tester) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      final logo = find.descendant(
        of: find.byKey(const Key('account-sign-in')),
        matching: find.byType(GoogleLogo),
      );
      expect(logo, findsOneWidget);
      expect(tester.getSize(logo), const Size(24, 24));
    });

    testWidgets('signed in shows the initial, name and sign out', (
      tester,
    ) async {
      phone(tester);
      final store = MemoryStore()
        ..settings[accountSetting] =
            '{"token":"vuse1.payload.sig","expiresAt":"${DateTime.now().toUtc().add(const Duration(days: 10)).toIso8601String()}","email":"learner@example.com","name":"Test Learner"}';
      await tester.pumpWidget(plainApp(screen(store)));
      await tester.pumpAndSettle();
      expect(find.text('Test Learner'), findsOneWidget);
      expect(find.text('learner@example.com'), findsOneWidget);
      expect(find.text('T'), findsOneWidget);
      expect(find.byKey(const Key('account-sign-out')), findsOneWidget);
      expect(find.byType(GoogleLogo), findsNothing);
    });

    testWidgets('each section opens its own page and Back returns', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      final pages = <String, (String, Finder)>{
        'appearance': (en.appearanceSection, find.text(en.themeSection)),
        'reminders': (
          en.remindersSection,
          find.byKey(const Key('reminders-switch')),
        ),
        'backup': (en.settingsBackupSection, find.text(en.exportAction)),
        'ai': (en.aiSection, find.text(en.saveConnection)),
        'about': (en.aboutSection, find.text(en.aboutBody)),
      };
      for (final entry in pages.entries) {
        await openSection(tester, entry.key);
        expect(find.byType(AppBar), findsOneWidget, reason: entry.key);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(entry.value.$1),
          ),
          findsOneWidget,
          reason: entry.key,
        );
        expect(entry.value.$2, findsOneWidget, reason: entry.key);
        expect(find.byKey(const Key('account-sign-in')), findsNothing);
        await leaveSection(tester);
        expect(find.byKey(const Key('account-sign-in')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(en.settings),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('the backup page holds export, restore and erase', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      await openSection(tester, 'backup');
      expect(find.text(en.exportAction), findsOneWidget);
      expect(find.text(en.restoreAction), findsOneWidget);
      expect(find.byKey(const Key('delete-all')), findsOneWidget);
    });

    testWidgets('the AI page holds the connection form', (tester) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      await openSection(tester, 'ai');
      expect(find.text(en.serviceUrlLabel), findsOneWidget);
      expect(find.text(en.accessCodeLabel), findsOneWidget);
    });

    testWidgets('Show in history closes the page and Settings', (tester) async {
      phone(tester);
      bool? result;
      final store = MemoryStore();
      final backup = Backup(
        exportedAt: DateTime.utc(2026, 11, 4),
        sessions: [fixtureBase('imported')],
      );
      await tester.pumpWidget(
        plainApp(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => screen(
                        store,
                        source: _FakeSource(backup),
                        canShowHistory: true,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await openSection(tester, 'backup');
      await tester.tap(find.text(en.restoreAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.restoreAdd(1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.showInHistory));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.byType(SettingsScreen), findsNothing);
    });
  });

  group('Theme picker', () {
    testWidgets('changes the live notifier and saves the setting', (
      tester,
    ) async {
      phone(tester);
      final mode = ValueNotifier(ThemeMode.system);
      final store = MemoryStore();
      await tester.pumpWidget(app(screen(store), mode: mode));
      await tester.pumpAndSettle();
      expect(find.text('System default · English'), findsOneWidget);
      await openSection(tester, 'appearance');
      await tester.tap(find.byKey(const Key('theme-dark')));
      await tester.pumpAndSettle();
      expect(mode.value, ThemeMode.dark);
      expect(store.settings[themeSetting], 'dark');
      expect(brightnessOf(tester), Brightness.dark);
      await tester.tap(find.byKey(const Key('theme-light')));
      await tester.pumpAndSettle();
      expect(mode.value, ThemeMode.light);
      expect(store.settings[themeSetting], 'light');
      expect(brightnessOf(tester), Brightness.light);
      await tester.tap(find.byKey(const Key('theme-system')));
      await tester.pumpAndSettle();
      expect(mode.value, ThemeMode.system);
      expect(store.settings[themeSetting], 'system');
      await leaveSection(tester);
      expect(find.text('System default · English'), findsOneWidget);
    });

    testWidgets('the saved mode is the selected row', (tester) async {
      phone(tester);
      final mode = ValueNotifier(ThemeMode.dark);
      await tester.pumpWidget(app(screen(MemoryStore()), mode: mode));
      await tester.pumpAndSettle();
      await openSection(tester, 'appearance');
      Finder check(String name) => find.descendant(
        of: find.byKey(Key('theme-$name')),
        matching: find.byIcon(Icons.check),
      );
      expect(check('dark'), findsOneWidget);
      expect(check('light'), findsNothing);
      expect(check('system'), findsNothing);
    });

    testWidgets('a failed save keeps the mode and says so', (tester) async {
      phone(tester);
      final mode = ValueNotifier(ThemeMode.system);
      await tester.pumpWidget(app(screen(_ThemeFailingStore()), mode: mode));
      await tester.pumpAndSettle();
      await openSection(tester, 'appearance');
      await tester.tap(find.byKey(const Key('theme-dark')));
      await tester.pumpAndSettle();
      expect(mode.value, ThemeMode.system);
      expect(find.text(en.themeSaveFailed), findsOneWidget);
    });

    testWidgets('without a theme scope the rows are disabled', (tester) async {
      phone(tester);
      await tester.pumpWidget(plainApp(screen(MemoryStore())));
      await tester.pumpAndSettle();
      await openSection(tester, 'appearance');
      for (final mode in ThemeMode.values) {
        final row = tester.widget<VuseListRow>(
          find.byKey(Key('theme-${mode.name}')),
        );
        expect(row.onTap, isNull);
      }
    });

    testWidgets('both themes lay out the root and every page', (tester) async {
      phone(tester);
      for (final brightness in [ThemeMode.light, ThemeMode.dark]) {
        final mode = ValueNotifier(brightness);
        await tester.pumpWidget(app(screen(MemoryStore()), mode: mode));
        await tester.pumpAndSettle();
        for (final key in [
          'appearance',
          'reminders',
          'backup',
          'ai',
          'about',
        ]) {
          await openSection(tester, key);
          await leaveSection(tester);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Google logo', () {
    testWidgets('paints the four brand colours', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: GoogleLogo(size: 48)),
        ),
      );
      final painted = tester.renderObject<RenderBox>(
        find.descendant(
          of: find.byType(GoogleLogo),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(
        painted,
        paints
          ..path(color: const Color(0xFFEA4335))
          ..path(color: const Color(0xFF4285F4))
          ..path(color: const Color(0xFFFBBC05))
          ..path(color: const Color(0xFF34A853)),
      );
    });

    testWidgets('puts each colour in its place', (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(key: key, child: const GoogleLogo(size: 96)),
          ),
        ),
      );
      final bytes = await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final data = await image.toByteData();
        return (data!, image.width);
      });
      final (data, width) = bytes!;
      Color at(int x, int y) {
        final i = (y * width + x) * 4;
        return Color.fromARGB(
          data.getUint8(i + 3),
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
      }

      expect(at(48, 8), const Color(0xFFEA4335));
      expect(at(86, 48), const Color(0xFF4285F4));
      expect(at(10, 48), const Color(0xFFFBBC05));
      expect(at(48, 88), const Color(0xFF34A853));
      expect(at(48, 30).a, 0);
      expect(at(1, 1).a, 0);
    });

    test('the path parser reads relative, absolute and implicit segments', () {
      final path = parseSvgPath('M1 1h2v2H1z');
      final bounds = path.getBounds();
      expect(bounds, const Rect.fromLTRB(1, 1, 3, 3));
      final curve = parseSvgPath('M0 0c1 0 2 1 2 2s1 1 2 0');
      expect(curve.getBounds().right, 4);
      expect(() => parseSvgPath('M0 0A1 1 0 0 1 2 2'), throwsFormatException);
    });
  });
}
