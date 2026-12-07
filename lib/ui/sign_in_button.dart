import 'package:flutter/material.dart';

import 'design.dart';
import 'google_logo.dart';
import 'l10n.dart';

class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    super.key,
    required this.onPressed,
    this.signingIn = false,
  });
  final VoidCallback? onPressed;
  final bool signingIn;

  static const _spinner = SizedBox.square(
    dimension: 24,
    child: Padding(
      padding: EdgeInsets.all(3),
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return OutlinedButton(
      onPressed: signingIn ? null : onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        side: BorderSide(color: VuseColors.outline),
        foregroundColor: VuseColors.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          signingIn ? _spinner : const GoogleLogo(),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              signingIn ? l10n.accountSigningIn : l10n.accountSignIn,
              style: const TextStyle(
                fontFamily: VuseType.sans,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
