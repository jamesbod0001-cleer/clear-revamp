import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class StaffMfaService {
  Future<bool> enabled() async => (await Amplify.Auth.getPlugin(AmplifyAuthCognito.pluginKey).fetchMfaPreference()).enabled.contains(MfaType.totp);
  Future<TotpSetupDetails> begin() async {
    final attributes = await Amplify.Auth.fetchUserAttributes();
    String? email;
    for (final attribute in attributes) {
      if (attribute.userAttributeKey == AuthUserAttributeKey.email) email = attribute.value;
    }
    final details = await Amplify.Auth.setUpTotp();
    return email == null ? details : TotpSetupDetails(sharedSecret: details.sharedSecret, username: email);
  }
  Future<void> confirm(String code) async {
    await Amplify.Auth.verifyTotpSetup(code);
    await Amplify.Auth.getPlugin(AmplifyAuthCognito.pluginKey).updateMfaPreference(totp: MfaPreference.preferred);
    if (!await enabled()) throw StateError('Authenticator setup could not be confirmed.');
  }
}
final staffMfaServiceProvider = Provider((_) => StaffMfaService());
final staffMfaEnabledProvider = FutureProvider.autoDispose((ref) => ref.watch(staffMfaServiceProvider).enabled());

/// Enrollment stays on the user's device; never logs or persists the setup secret.
class StaffMfaGate extends HookConsumerWidget {
  const StaffMfaGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(staffMfaEnabledProvider);
    final secret = useState<TotpSetupDetails?>(null);
    final error = useState<String?>(null);
    final busy = useState(false);
    final code = useTextEditingController();
    Future<void> act(Future<void> Function() action) async {
      if (busy.value) return;
      busy.value = true; error.value = null;
      try { await action(); }
      catch (e) { if (context.mounted) error.value = e is AuthException ? e.message : tr.authenticatorSetupFailed; }
      finally { if (context.mounted) busy.value = false; }
    }
    return enabled.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(tr.authenticatorStatusFailed), TextButton(onPressed: () => ref.invalidate(staffMfaEnabledProvider), child: Text(tr.retry)), TextButton(onPressed: () => Amplify.Auth.signOut(), child: Text(tr.signOut))]))),
      data: (ready) {
        if (ready) return child;
        return Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.setUpStaffAuthenticator, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16), Text(tr.staffAuthenticatorInstructions),
          const SizedBox(height: 16),
          if (secret.value == null) FilledButton(onPressed: busy.value ? null : () => act(() async { final value = await ref.read(staffMfaServiceProvider).begin(); if (context.mounted) secret.value = value; }), child: Text(tr.setUpAuthenticator))
          else ...[
            Center(child: Semantics(label: tr.scanAuthenticatorQr, child: QrImageView(
              data: secret.value!.getSetupUri(appName: 'Cleer Admin').toString(),
              size: 224, padding: const EdgeInsets.all(16), backgroundColor: Colors.white,
            ))),
            const SizedBox(height: 8), Text(tr.scanAuthenticatorQr, textAlign: TextAlign.center),
            ExpansionTile(title: Text(tr.cannotScanAuthenticatorQr), children: [
              Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr.authenticatorManualKey), const SizedBox(height: 8), SelectableText(secret.value!.sharedSecret)])),
            ]),
            const SizedBox(height: 16),
            TextField(controller: code, enabled: !busy.value, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)], decoration: InputDecoration(labelText: tr.authenticatorCode)),
            const SizedBox(height: 16),
            FilledButton(onPressed: busy.value ? null : () => act(() async {
              if (code.text.length != 6) { error.value = tr.enterSixDigitAuthenticatorCode; return; }
              await ref.read(staffMfaServiceProvider).confirm(code.text);
              if (!context.mounted) return;
              secret.value = null; code.clear(); ref.invalidate(staffMfaEnabledProvider);
            }), child: Text(tr.confirmIdentity)),
          ],
          if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!)),
          if (busy.value) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          TextButton(onPressed: busy.value ? null : () => Amplify.Auth.signOut(), child: Text(tr.signOut)),
        ])))));
      },
    );
  }
}
