import 'package:amplify_authenticator/amplify_authenticator.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Prototype "Sign in" (ad1): INTERNAL · RESTRICTED ACCESS, work email and password, then Continue.
/// It drives Amplify's own state, so the staff gate, MFA setup and session handling are unchanged.
class StaffSignInScreen extends StatefulWidget {
  const StaffSignInScreen({super.key, required this.state});

  final AuthenticatorState state;

  @override
  State<StaffSignInScreen> createState() => _StaffSignInScreenState();
}

class _StaffSignInScreenState extends State<StaffSignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canContinue => _emailPattern.hasMatch(_email.text.trim()) && _password.text.length >= 8;

  Future<void> _continue() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    widget.state.username = _email.text.trim();
    widget.state.password = _password.text;
    await widget.state.signIn();
    if (!mounted) return;
    // Still on this step means Amplify rejected the attempt; a success moves to the next step by itself.
    final stillHere = widget.state.currentStep == AuthenticatorStep.signIn;
    setState(() {
      _busy = false;
      _failed = stillHere;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: widget.state.formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr.staffRestrictedAccess, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue700)),
          const SizedBox(height: 8),
          Text(tr.staffSignInHeading, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(tr.staffSignInBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 20),
          if (_failed) ...[
            Text(tr.staffSignInFailed, style: const TextStyle(color: AppColors.error, fontSize: 13)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: tr.staffWorkEmail, hintText: tr.staffWorkEmailHint, errorText: _email.text.length > 5 && !_emailPattern.hasMatch(_email.text.trim()) ? tr.staffInvalidEmail : null),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(labelText: tr.staffPassword, helperText: tr.staffPasswordHint),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _canContinue && !_busy ? _continue() : null,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _canContinue && !_busy ? _continue : null,
            child: Text(_busy ? '…' : tr.staffContinue),
          ),
        ],
      ),
    );
  }
}

/// Prototype "Two-factor verification" (ad2): the 6-digit code from the staff authenticator app.
class StaffTwoFactorScreen extends StatefulWidget {
  const StaffTwoFactorScreen({super.key, required this.state});

  final AuthenticatorState state;

  @override
  State<StaffTwoFactorScreen> createState() => _StaffTwoFactorScreenState();
}

class _StaffTwoFactorScreenState extends State<StaffTwoFactorScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  bool get _canVerify => RegExp(r'^\d{6}$').hasMatch(_code.text);

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    widget.state.confirmationCode = _code.text;
    await widget.state.confirmTotp();
    if (!mounted) return;
    final stillHere = widget.state.currentStep == AuthenticatorStep.confirmSignInWithTotpMfaCode;
    setState(() {
      _busy = false;
      _failed = stillHere;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: widget.state.formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr.staffTwoFactorHeading, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(tr.staffTwoFactorBody(widget.state.username)),
          const SizedBox(height: 20),
          if (_failed) ...[
            Text(tr.staffCodeIncorrect, style: const TextStyle(color: AppColors.error, fontSize: 13)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 6,
            decoration: InputDecoration(labelText: tr.staffSixDigitCode, hintText: tr.staffSixDigitHint, counterText: ''),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _canVerify && !_busy ? _verify() : null,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr.staffLostAuthenticatorTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(tr.staffLostAuthenticatorBody, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _canVerify && !_busy ? _verify : null,
            child: Text(_busy ? '…' : tr.staffVerifyAndSignIn),
          ),
        ],
      ),
    );
  }
}
