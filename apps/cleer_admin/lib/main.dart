import 'dart:async';

import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_authenticator/amplify_authenticator.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_storage_s3/amplify_storage_s3.dart';
import 'package:cleer_admin/routing/admin_router.dart';
import 'package:cleer_admin/ui/auth/staff_sign_in_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const navy = AppColors.secondary;
const green = AppColors.primary;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final outputs = await rootBundle.loadString('amplify_outputs.json');
  await Amplify.addPlugins([AmplifyAuthCognito(), AmplifyAPI(), AmplifyStorageS3()]);
  await Amplify.configure(outputs);
  runApp(const StaffSessionScope(child: CleerAdminApp()));
}

/// Everything the console remembers (who is signed in, their role, loaded pages) belongs to one staff sign-in.
/// When that sign-in ends, all of it is thrown away, so the next person on this browser never sees the last person's name, role or data.
class StaffSessionScope extends StatefulWidget {
  const StaffSessionScope({super.key, required this.child, this.authEvents});
  final Widget child;
  /// Sign-in events; tests pass their own.
  final Stream<AuthHubEvent>? authEvents;
  @override
  State<StaffSessionScope> createState() => _StaffSessionScopeState();
}

class _StaffSessionScopeState extends State<StaffSessionScope> {
  static const _ended = {AuthHubEventType.signedOut, AuthHubEventType.sessionExpired, AuthHubEventType.userDeleted};
  StreamSubscription<AuthHubEvent>? _sub;
  int _signIn = 0;

  @override
  void initState() {
    super.initState();
    void onEvent(AuthHubEvent e) { if (_ended.contains(e.type) && mounted) setState(() => _signIn++); }
    _sub = widget.authEvents?.listen(onEvent) ?? Amplify.Hub.listen(HubChannel.Auth, onEvent);
  }

  @override
  void dispose() { _sub?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) => ProviderScope(key: ValueKey(_signIn), child: widget.child);
}

class CleerAdminApp extends ConsumerWidget {
  const CleerAdminApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: navy, primary: navy, secondary: green, surface: Colors.white),
      scaffoldBackgroundColor: AppColors.surfaceMuted,
      cardTheme: CardThemeData(elevation: 0, color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border))),
      dividerColor: AppColors.surfaceSoft,
      visualDensity: VisualDensity.compact,
    );
    // Staff sign in with email + password + TOTP (MFA set to OPTIONAL in auth/resource.ts; enforce for ADMIN in Cognito console).
    // Public customer signup is excluded; non-staff identities are still refused by the backend.
    return Authenticator(
      initialStep: AuthenticatorStep.signIn,
      authenticatorBuilder: (context, state) {
        if ([AuthenticatorStep.verifyUser, AuthenticatorStep.confirmVerifyUser].contains(state.currentStep)) {
          return Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.staffPhoneVerificationOptional), const SizedBox(height: 16), FilledButton(onPressed: state.skipVerifyUser, child: Text(tr.continueToStaffSetup)),
          ])))));
        }
        // Prototype sign-in and two-factor screens (ui/auth/staff_sign_in_screens.dart), on Amplify's own state.
        if (state.currentStep == AuthenticatorStep.signIn || state.currentStep == AuthenticatorStep.confirmSignInWithTotpMfaCode) {
          final twoFactor = state.currentStep == AuthenticatorStep.confirmSignInWithTotpMfaCode;
          return Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: twoFactor ? StaffTwoFactorScreen(state: state) : StaffSignInScreen(state: state)))));
        }
        if ([AuthenticatorStep.signUp, AuthenticatorStep.onboarding].contains(state.currentStep)) {
          return Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.staffSignIn, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12), Text(tr.staffInviteOnly), const SizedBox(height: 20), SignInForm(),
          ])))));
        }
        return null;
      },
      child: MaterialApp.router(
        onGenerateTitle: (_) => tr.cleerAdmin,
        theme: theme,
        routerConfig: ref.watch(adminRouterProvider),
        builder: Authenticator.builder(),
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}
