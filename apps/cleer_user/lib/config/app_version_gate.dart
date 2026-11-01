import 'package:cleer_core/config/app_config.dart';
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
    final response = await Amplify.API.query(request: GraphQLRequest<String>(
      document: r'query C($kind: String!) { publicLookup(kind: $kind) }',
      variables: {'kind': 'appConfig'},
      authorizationMode: APIAuthorizationType.apiKey,
    )).response;
    var config = (jsonDecode(response.data!) as Map)['publicLookup'];
    while (config is String) {
      config = jsonDecode(config);
    }
    final minBuild = ((config as Map)['minAppBuild'] as num?)?.toInt() ?? 0;
    final build = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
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
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Please update Cleer', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                const Text('This version can’t make changes to your agreements any more. Your money is safe in escrow.', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton(onPressed: () => launchUrl(Uri.parse('${AppConfig.publicBaseUrl}/app'), mode: LaunchMode.externalApplication), child: const Text('Update now')),
              ]),
            ),
          ),
        ),
      );
}
