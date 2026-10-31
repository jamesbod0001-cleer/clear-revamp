import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_authenticator/amplify_authenticator.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_storage_s3/amplify_storage_s3.dart';
import 'package:cleer_admin/routing/admin_router.dart';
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
  runApp(const ProviderScope(child: CleerAdminApp()));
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
    // No self sign-up value: non-staff accounts get FORBIDDEN from adminQuery('me') and see the no-access screen.
    return Authenticator(
      initialStep: AuthenticatorStep.signIn,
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
