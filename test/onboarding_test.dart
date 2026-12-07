import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/account.dart';
import 'package:vuse/data/assessment_client.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/session_screen.dart';
import 'package:vuse/ui/welcome_screen.dart';

import 'account_test.dart' show FakeIdentity, client;
import 'app_test.dart' show answerAndCheck, app, en, feedbackFor, newSession;
import 'backup_fixtures.dart';
import 'library_test.dart' show phone;
import 'memory_store.dart';

Future<({String token, DateTime expiresAt})> _exchange(
  String base,
  String idToken,
) async => (
  token: 'vuse1.session.sig',
  expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
);

class SignedInChecker implements AssessmentService {
  SignedInChecker(this.store);
  final MemoryStore store;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    calls++;
    if (store.settings[accountSetting] == null) {
      throw const AssessmentFailure('signed_out');
    }
    return feedbackFor(source, answer);
  }
}

void main() {
  testWidgets('a new library opens the welcome once, then the sample', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(app(VuseHome(store: store, welcome: true)));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text(en.welcomeTitle), findsOneWidget);
    expect(find.text(en.welcomeStepCheck), findsOneWidget);
    expect(store.settings[welcomeSetting], '1');

    await tester.tap(find.text(en.welcomeStart));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.text(en.designFirstRunTry), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(VuseHome(store: store, welcome: true)));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsNothing);
  });

  testWidgets('someone who already has sessions never sees the welcome', (
    tester,
  ) async {
    final store = MemoryStore()..sessions['one'] = fixtureBase('one');
    await tester.pumpWidget(app(VuseHome(store: store, welcome: true)));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(store.settings[welcomeSetting], '1');
  });

  testWidgets('signing in from the welcome stores the account and closes it', (
    tester,
  ) async {
    phone(tester, height: 2400);
    final store = MemoryStore();
    final identity = FakeIdentity()..problem = SignInProblem.noAccount;
    bool? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WelcomeScreen(
                      store: store,
                      googleClient: client,
                      identity: identity,
                      exchange: _exchange,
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
    expect(find.text(en.welcomeSignInNote), findsOneWidget);
    expect(find.text(en.welcomeLater), findsOneWidget);

    await tester.tap(find.byKey(const Key('welcome-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text(en.accountNoGoogle), findsOneWidget);
    expect(await savedAccount(store), isNull);

    identity.problem = null;
    await tester.tap(find.byKey(const Key('welcome-sign-in')));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(find.byType(WelcomeScreen), findsNothing);
    expect((await savedAccount(store))?.email, 'learner@example.com');
  });

  testWidgets('a signed-out check offers Google sign-in and then checks', (
    tester,
  ) async {
    phone(tester, height: 2400);
    final store = MemoryStore();
    final checker = SignedInChecker(store);
    await tester.pumpWidget(
      app(
        SessionScreen(
          initialSession: newSession(),
          store: store,
          assessmentService: checker,
          googleClient: client,
          identity: FakeIdentity(),
          exchange: _exchange,
        ),
      ),
    );
    await answerAndCheck(tester, 'The function runs first.');
    expect(find.text(en.checkSignInBody), findsOneWidget);
    expect(find.text(en.errorSignedOut), findsNothing);
    expect(store.sessions['one']!.attempts, hasLength(1));

    await tester.ensureVisible(find.byKey(const Key('check-sign-in')));
    await tester.tap(find.byKey(const Key('check-sign-in')));
    await tester.pumpAndSettle();
    expect(checker.calls, 2);
    expect(find.text(en.checkSignInBody), findsNothing);
    expect(store.sessions['one']!.attempts, hasLength(1));
    expect(store.sessions['one']!.attempts.single.feedback, isNotNull);
  });

  testWidgets('without a Google client the check keeps the access message', (
    tester,
  ) async {
    phone(tester, height: 2400);
    final store = MemoryStore();
    await tester.pumpWidget(
      app(
        SessionScreen(
          initialSession: newSession(),
          store: store,
          assessmentService: SignedInChecker(store),
          googleClient: '',
        ),
      ),
    );
    await answerAndCheck(tester, 'The function runs first.');
    expect(find.byKey(const Key('check-sign-in')), findsNothing);
    expect(find.textContaining(en.errorAccess), findsOneWidget);
  });
}
