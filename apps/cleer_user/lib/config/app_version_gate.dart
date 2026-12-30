import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// True when the server says this build is too old. Network problems never lock anyone out here:
/// the server refuses an old build's writes anyway.
Future<bool> isUpdateRequired() async {
  if (kIsWeb) return false;
  try {
    final response = await Amplify.API
        .query(
          request: GraphQLRequest<String>(
            document: r'query C($kind: String!) { publicLookup(kind: $kind) }',
            variables: {'kind': 'appConfig'},
            authorizationMode: APIAuthorizationType.apiKey,
          ),
        )
        .response;
    var config = (jsonDecode(response.data!) as Map)['publicLookup'];
    while (config is String) {
      config = jsonDecode(config);
    }
    final minBuild = ((config as Map)['minAppBuild'] as num?)?.toInt() ?? 0;
    final build =
        int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    return build < minBuild;
  } catch (_) {
    return false;
  }
}

class UpdateRequiredApp extends StatelessWidget {
  const UpdateRequiredApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Please update Cleer',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Text(
                'This version can’t make changes to your agreements any more. Your money is held safely.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => launchUrl(
                  Uri.parse('${AppConfig.publicBaseUrl}/app'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Update now'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shown instead of the app when a release build was made without saying which environment it is for
/// (`--dart-define=APP_ENV=main`, `testing` or `develop`). Nothing is loaded and nobody can sign in.
class BuildNotConfiguredApp extends StatelessWidget {
  const BuildNotConfiguredApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cleer can’t open',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 12),
              Text(
                'This copy of the app was not set up correctly. Your money is held safely. Please update Cleer or try again later.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shown while the app starts. It has no Navigator on purpose: a Navigator reports its route ("/") to the browser,
/// which replaced the address the web app was opened with, so deal links (/a/<code>) and every other link landed on
/// onboarding instead of their page (test/startup_loading_keeps_link_test.dart).
class StartupLoadingApp extends StatelessWidget {
  const StartupLoadingApp({super.key});

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: AppColors.secondary,
      child: Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    ),
  );
}
