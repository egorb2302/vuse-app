import 'package:flutter/material.dart';

import '../data/account.dart';
import '../data/session_store.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';
import 'settings_screen.dart';
import 'sign_in_button.dart';

const welcomeSetting = 'welcomeSeen';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.store,
    this.googleClient = googleClientId,
    this.identity = const DeviceGoogleIdentity(),
    this.exchange = exchangeGoogleToken,
  });
  final SessionRepository store;
  final String googleClient;
  final GoogleIdentity identity;
  final SessionExchange exchange;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _signingIn = false;
  String Function(AppLocalizations l10n)? _problem;

  Future<void> _signIn() async {
    if (_signingIn) return;
    setState(() {
      _signingIn = true;
      _problem = null;
    });
    String Function(AppLocalizations l10n)? problem;
    Account? account;
    try {
      account = await signInWithGoogle(
        store: widget.store,
        baseUrl: await widget.store.setting('apiBase') ?? defaultApiBase,
        clientId: widget.googleClient,
        identity: widget.identity,
        exchange: widget.exchange,
      );
    } on SignInException catch (error) {
      problem = (l10n) => signInMessage(l10n, error.problem);
    } catch (_) {
      problem = (l10n) => l10n.accountFailed;
    }
    if (!mounted) return;
    if (account != null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _signingIn = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: VuseColors.onSurfaceVariant);
    final steps = [
      l10n.welcomeStepRead,
      l10n.welcomeStepExplain,
      l10n.welcomeStepCheck,
      l10n.welcomeStepReturn,
    ];
    final canSignIn = widget.googleClient.isNotEmpty;
    return PopScope(
      canPop: !_signingIn,
      child: Scaffold(
        body: SafeArea(
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(
              VuseSpace.edge,
              40,
              VuseSpace.edge,
              24,
            ),
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.welcomeTitle,
                  style: VuseType.materialTitle.copyWith(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    height: 1.12,
                    letterSpacing: -0.4,
                    color: VuseColors.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.welcomeIntro,
                style: Theme.of(context).textTheme.bodyLarge!
                    .copyWith(color: VuseColors.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              for (final (index, step) in steps.indexed)
                _Step(number: index + 1, text: step),
              const SizedBox(height: 12),
              Text(
                canSignIn ? l10n.welcomeSignInNote : l10n.welcomeOfflineNote,
                style: muted,
              ),
              if (_problem != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(_problem!(l10n), error: true),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canSignIn) ...[
                  GoogleSignInButton(
                    key: const Key('welcome-sign-in'),
                    signingIn: _signingIn,
                    onPressed: _signIn,
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _signingIn
                        ? null
                        : () => Navigator.pop(context, false),
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: VuseColors.onSurfaceVariant,
                    ),
                    child: Text(l10n.welcomeLater),
                  ),
                ] else
                  XLButton(
                    height: 72,
                    label: l10n.welcomeStart,
                    onPressed: () => Navigator.pop(context, false),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: VuseColors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontFamily: VuseType.sans,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: VuseColors.onPrimaryContainer,
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyLarge!
                  .copyWith(color: VuseColors.onSurface),
            ),
          ),
        ),
      ],
    ),
  );
}
