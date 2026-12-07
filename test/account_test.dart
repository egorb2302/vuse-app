import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/account.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/settings_screen.dart';

import 'memory_store.dart';
import 'settings_nav.dart';

const client =
    '123456789012-abcdefghijklmnopqrstuvwxyz012345.apps.googleusercontent.com';
final en = lookupAppLocalizations(const Locale('en'));

class FakeIdentity implements GoogleIdentity {
  GoogleIdentityResult? next = const GoogleIdentityResult(
    idToken: 'header.payload.signature',
    email: 'learner@example.com',
    name: 'Test Learner',
  );
  SignInProblem? problem;
  final clients = <String>[];
  int signOuts = 0;

  @override
  Future<GoogleIdentityResult?> signIn(String clientId) async {
    clients.add(clientId);
    if (problem != null) throw SignInException(problem!);
    return next;
  }

  @override
  Future<void> signOut() async => signOuts++;
}

class RecordingService implements AssessmentService {
  RecordingService(this.token, this.log, {this.failure});
  final String token;
  final List<String> log;
  final AssessmentFailure? failure;

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    log.add(token);
    if (failure != null) throw failure!;
    return {'ok': true};
  }
}

class _Gated implements AssessmentService {
  _Gated(this.token, this.meanwhile);
  final String token;
  final Future<void> Function() meanwhile;

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    await meanwhile();
    throw const AssessmentFailure('access_denied');
  }
}

String accountJson({DateTime? expires, String token = 'vuse1.payload.sig'}) =>
    jsonEncode({
      'token': token,
      'expiresAt':
          (expires ?? DateTime.now().toUtc().add(const Duration(days: 10)))
              .toIso8601String(),
      'email': 'learner@example.com',
      'name': 'Test Learner',
    });

Widget app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable).first;
  final hit = find.descendant(of: page, matching: finder);
  if (hit.evaluate().isEmpty) {
    tester.state<ScrollableState>(page).position.jumpTo(0);
    await tester.pump();
  }
  if (hit.evaluate().isEmpty) {
    await tester.scrollUntilVisible(hit, 200, scrollable: page);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('checks choose the access code first, then the Google session', () {
    test('a saved access code is used even when signed in', () async {
      final store = MemoryStore()
        ..settings['gatewayToken'] = 'owner-code'
        ..settings[accountSetting] = accountJson();
      final log = <String>[];
      final service = AccountAssessmentService(
        store: store,
        baseUrl: 'https://vuse.test',
        language: 'en',
        build: (token) => RecordingService(token, log),
      );
      await service.assess(source: 's', goal: 'g', answer: 'a');
      expect(log, ['owner-code']);
    });

    test('without a code the session token is used', () async {
      final store = MemoryStore()..settings[accountSetting] = accountJson();
      final log = <String>[];
      await AccountAssessmentService(
        store: store,
        baseUrl: 'https://vuse.test',
        language: 'en',
        build: (token) => RecordingService(token, log),
      ).assess(source: 's', goal: 'g', answer: 'a');
      expect(log, ['vuse1.payload.sig']);
    });

    test('a refused session is forgotten and reported as expired', () async {
      final store = MemoryStore()..settings[accountSetting] = accountJson();
      final log = <String>[];
      final service = AccountAssessmentService(
        store: store,
        baseUrl: 'https://vuse.test',
        language: 'en',
        build: (token) => RecordingService(
          token,
          log,
          failure: const AssessmentFailure('access_denied'),
        ),
      );
      await expectLater(
        service.assess(source: 's', goal: 'g', answer: 'a'),
        throwsA(
          isA<AssessmentFailure>().having(
            (f) => f.code,
            'code',
            'session_expired',
          ),
        ),
      );
      expect(store.settings[accountSetting], '');
      await expectLater(
        service.assess(source: 's', goal: 'g', answer: 'a'),
        throwsA(
          isA<AssessmentFailure>().having((f) => f.code, 'code', 'signed_out'),
        ),
      );
      expect(log, ['vuse1.payload.sig']);
    });

    test('other failures keep the session', () async {
      final store = MemoryStore()..settings[accountSetting] = accountJson();
      final service = AccountAssessmentService(
        store: store,
        baseUrl: 'https://vuse.test',
        language: 'en',
        build: (token) => RecordingService(
          token,
          [],
          failure: const AssessmentFailure('local_quota_exhausted'),
        ),
      );
      await expectLater(
        service.assess(source: 's', goal: 'g', answer: 'a'),
        throwsA(
          isA<AssessmentFailure>().having(
            (f) => f.code,
            'code',
            'local_quota_exhausted',
          ),
        ),
      );
      expect(store.settings[accountSetting], isNot(''));
    });

    test('an expired or missing session asks to sign in without calling the service', () async {
      final log = <String>[];
      final expired = MemoryStore()
        ..settings[accountSetting] = accountJson(
          expires: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
        );
      final none = MemoryStore();
      for (final (store, code) in [
        (expired, 'session_expired'),
        (none, 'signed_out'),
      ]) {
        await expectLater(
          AccountAssessmentService(
            store: store,
            baseUrl: 'https://vuse.test',
            language: 'en',
            build: (token) => RecordingService(token, log),
          ).assess(source: 's', goal: 'g', answer: 'a'),
          throwsA(isA<AssessmentFailure>().having((f) => f.code, 'code', code)),
        );
      }
      expect(log, isEmpty);
      expect(
        assessmentMessage(en, const AssessmentFailure('session_expired')),
        en.errorSignInAgain,
      );
    });

    test('a stored account that is not a vuse session is ignored', () async {
      final store = MemoryStore()
        ..settings[accountSetting] = accountJson(token: 'google-id-token');
      expect(await savedAccount(store), isNull);
      store.settings[accountSetting] = '{broken';
      expect(await savedAccount(store), isNull);
    });
  });

  group('review fixes', () {
    test('a late refusal does not wipe a newer session', () async {
      final store = MemoryStore()..settings[accountSetting] = accountJson();
      final service = AccountAssessmentService(
        store: store,
        baseUrl: 'https://vuse.test',
        language: 'en',
        build: (token) => _Gated(token, () async {
          store.settings[accountSetting] = accountJson(
            token: 'vuse1.newer.sig',
          );
        }),
      );
      await expectLater(
        service.assess(source: 's', goal: 'g', answer: 'a'),
        throwsA(
          isA<AssessmentFailure>().having(
            (f) => f.code,
            'code',
            'session_expired',
          ),
        ),
      );
      expect((await savedAccount(store))!.token, 'vuse1.newer.sig');
    });

    test(
      'a local development service is used without any credential',
      () async {
        final log = <String>[];
        await AccountAssessmentService(
          store: MemoryStore(),
          baseUrl: 'http://127.0.0.1:8787',
          language: 'en',
          build: (token) => RecordingService(token, log),
        ).assess(source: 's', goal: 'g', answer: 'a');
        expect(log, ['']);
      },
    );

    test('signed out wording matches whether the build has Google sign-in', () {
      expect(googleClientId, isEmpty);
      expect(
        assessmentMessage(en, const AssessmentFailure('signed_out')),
        en.errorAccess,
      );
      expect(
        assessmentMessage(
          en,
          const AssessmentFailure('signed_out'),
          signInAvailable: true,
        ),
        en.errorSignedOut,
      );
      expect(signInMessage(en, SignInProblem.noService), en.errorNotConfigured);
    });

    test(
      'without a service address the check says so before asking to sign in',
      () async {
        final log = <String>[];
        for (final base in ['', 'not a url']) {
          await expectLater(
            AccountAssessmentService(
              store: MemoryStore(),
              baseUrl: base,
              language: 'en',
              build: (token) => RecordingService(token, log),
            ).assess(source: 's', goal: 'g', answer: 'a'),
            throwsA(
              isA<AssessmentFailure>().having(
                (f) => f.code,
                base,
                'not_configured',
              ),
            ),
          );
        }
        expect(log, isEmpty);
      },
    );

    group('native channel', () {
      const channel = MethodChannel('dev.vuse.vuse/account');
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      tearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<Object?> run(Future<Object?> Function(MethodCall call) handler) {
        messenger.setMockMethodCallHandler(channel, handler);
        return const DeviceGoogleIdentity().signIn(client);
      }

      test('a result, a cancel and every error code map as intended', () async {
        MethodCall? seen;
        final result = await run((call) async {
          seen = call;
          return {'idToken': 'id', 'email': 'e@example.com', 'name': ''};
        }) as GoogleIdentityResult;
        expect(seen!.method, 'signIn');
        expect(seen!.arguments, {'clientId': client});
        expect(result.idToken, 'id');
        expect(result.email, 'e@example.com');
        expect(
          await run((call) async => throw PlatformException(code: 'cancelled')),
          isNull,
        );
        for (final (code, problem) in [
          ('no_account', SignInProblem.noAccount),
          ('not_configured', SignInProblem.notConfigured),
          ('unavailable', SignInProblem.unavailable),
          ('network', SignInProblem.network),
          ('busy', SignInProblem.failed),
          ('something_new', SignInProblem.failed),
        ]) {
          await expectLater(
            run((call) async => throw PlatformException(code: code)),
            throwsA(
              isA<SignInException>().having((e) => e.problem, code, problem),
            ),
          );
        }
        await expectLater(
          run((call) async => {'email': 'e@example.com'}),
          throwsA(
            isA<SignInException>().having(
              (e) => e.problem,
              'missing token',
              SignInProblem.failed,
            ),
          ),
        );
      });

      test('no native side means sign-in is unavailable', () async {
        messenger.setMockMethodCallHandler(channel, null);
        await expectLater(
          const DeviceGoogleIdentity().signIn(client),
          throwsA(
            isA<SignInException>().having(
              (e) => e.problem,
              'problem',
              SignInProblem.unavailable,
            ),
          ),
        );
      });
    });
  });

  group('signing in', () {
    test(
      'exchanges the Google token once and stores only the vuse session',
      () async {
        final store = MemoryStore();
        final identity = FakeIdentity();
        final exchanged = <(String, String)>[];
        final account = await signInWithGoogle(
          store: store,
          baseUrl: 'https://vuse.test',
          clientId: client,
          identity: identity,
          exchange: (base, idToken) async {
            exchanged.add((base, idToken));
            return (
              token: 'vuse1.session.sig',
              expiresAt: DateTime.utc(2026, 12, 5),
            );
          },
        );
        expect(identity.clients, [client]);
        expect(exchanged, [('https://vuse.test', 'header.payload.signature')]);
        expect(account!.label, 'Test Learner');
        final stored = store.settings[accountSetting]!;
        expect(stored, contains('vuse1.session.sig'));
        expect(stored, isNot(contains('header.payload.signature')));
      },
    );

    test('cancelling stores nothing and problems are passed on', () async {
      final store = MemoryStore();
      final identity = FakeIdentity()..next = null;
      Future<({String token, DateTime expiresAt})> neverCalled(
        String base,
        String idToken,
      ) => throw StateError('exchange must not run');
      expect(
        await signInWithGoogle(
          store: store,
          baseUrl: 'https://vuse.test',
          clientId: client,
          identity: identity,
          exchange: neverCalled,
        ),
        isNull,
      );
      expect(store.settings.containsKey(accountSetting), isFalse);
      identity.problem = SignInProblem.noAccount;
      await expectLater(
        signInWithGoogle(
          store: store,
          baseUrl: 'https://vuse.test',
          clientId: client,
          identity: identity,
          exchange: neverCalled,
        ),
        throwsA(isA<SignInException>()),
      );
      await expectLater(
        signInWithGoogle(
          store: store,
          baseUrl: 'https://vuse.test',
          clientId: '',
          identity: identity,
          exchange: neverCalled,
        ),
        throwsA(
          isA<SignInException>().having(
            (e) => e.problem,
            'problem',
            SignInProblem.notConfigured,
          ),
        ),
      );
    });
  });

  group('Settings account section', () {
    testWidgets('signing in and out from Settings', (tester) async {
      final store = MemoryStore()
        ..settings['apiBase'] = 'https://saved.vuse.test';
      final identity = FakeIdentity();
      final bases = <String>[];
      await tester.pumpWidget(
        app(
          SettingsScreen(
            store: store,
            googleClient: client,
            identity: identity,
            exchange: (base, idToken) async {
              bases.add(base);
              return (
                token: 'vuse1.session.sig',
                expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openSection(tester, 'ai');
      await reveal(tester, find.text('https://saved.vuse.test'));
      await tester.enterText(
        find.text('https://saved.vuse.test'),
        'https://typed-but-not-saved.vuse.test',
      );
      await tester.pumpAndSettle();
      await leaveSection(tester);
      await reveal(tester, find.text(en.accountSignIn));
      await tester.tap(find.text(en.accountSignIn));
      await tester.pumpAndSettle();
      expect(bases, ['https://saved.vuse.test']);
      await reveal(tester, find.text('Test Learner'));
      expect(find.text('learner@example.com'), findsOneWidget);
      expect(find.text(en.accountSignedIn('Test Learner')), findsOneWidget);
      expect(find.text(en.accountCodeFirst), findsNothing);
      expect(await savedAccount(store), isNotNull);

      await reveal(tester, find.text(en.accountSignOut));
      await tester.tap(find.text(en.accountSignOut));
      await tester.pumpAndSettle();
      expect(identity.signOuts, 1);
      expect(store.settings[accountSetting], '');
      await reveal(tester, find.text(en.accountSignIn));
      expect(find.text(en.accountSignedOut), findsOneWidget);
    });

    testWidgets('sign-in problems are explained and nothing is stored', (
      tester,
    ) async {
      final store = MemoryStore();
      final identity = FakeIdentity()..problem = SignInProblem.noAccount;
      await tester.pumpWidget(
        app(
          SettingsScreen(
            store: store,
            googleClient: client,
            identity: identity,
            exchange: (base, idToken) async =>
                throw const SignInException(SignInProblem.rejected),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text(en.accountSignIn));
      await tester.tap(find.text(en.accountSignIn));
      await tester.pumpAndSettle();
      await reveal(tester, find.text(en.accountNoGoogle));
      expect(find.text(en.accountNoGoogle), findsOneWidget);
      identity.problem = null;
      await reveal(tester, find.text(en.accountSignIn));
      await tester.tap(find.text(en.accountSignIn));
      await tester.pumpAndSettle();
      await reveal(tester, find.text(en.accountRejected));
      expect(find.text(en.accountRejected), findsOneWidget);
      expect(store.settings.containsKey(accountSetting), isFalse);
    });

    testWidgets('the section is hidden in a build without a client id', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(SettingsScreen(store: MemoryStore(), googleClient: '')),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text(en.accountSection), findsNothing);
      expect(find.text(en.accountSignIn), findsNothing);
    });

    testWidgets('a saved access code is named as taking precedence', (
      tester,
    ) async {
      final store = MemoryStore()
        ..settings['gatewayToken'] = 'owner-code'
        ..settings[accountSetting] = accountJson();
      await tester.pumpWidget(
        app(SettingsScreen(store: store, googleClient: client)),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text(en.accountCodeFirst));
      expect(find.text(en.accountCodeFirst), findsOneWidget);
    });

    testWidgets('the note follows the saved code, not the typed one', (
      tester,
    ) async {
      final store = MemoryStore()
        ..settings['apiBase'] = 'https://saved.vuse.test'
        ..settings[accountSetting] = accountJson();
      await tester.pumpWidget(
        app(SettingsScreen(store: store, googleClient: client)),
      );
      await tester.pumpAndSettle();
      await openSection(tester, 'ai');
      final codeField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == en.accessCodeLabel,
      );
      await reveal(tester, codeField);
      await tester.enterText(codeField, 'typed-owner-code-not-saved-yet');
      await tester.pumpAndSettle();
      expect(find.text(en.accountCodeFirst), findsNothing);
      await reveal(tester, find.text(en.saveConnection));
      await tester.tap(find.text(en.saveConnection));
      await tester.pumpAndSettle();
      expect(store.settings['gatewayToken'], 'typed-owner-code-not-saved-yet');
      await leaveSection(tester);
      await reveal(tester, find.text(en.accountCodeFirst));
      expect(find.text(en.accountCodeFirst), findsOneWidget);
    });
  });
}
