import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_push_notifications_pinpoint/amplify_push_notifications_pinpoint.dart';
import 'package:amplify_storage_s3/amplify_storage_s3.dart';
// The backend settings are about 400 KB of text. On the web they are their own file, fetched at start-up alongside the
// main script, so the main script stays under the host's 10 MB compression limit.
import 'package:cleer/amplify_outputs.dart' deferred as outputs;
// ignore: implementation_imports
import 'package:cleer_api/src/models/ModelProvider.dart';
import 'package:flutter/foundation.dart';

/// Whether this backend has push notifications set up. Testing does not: its settings carry no "notifications" part.
bool backendHasPush(String amplifyConfig) {
  try {
    final settings = jsonDecode(amplifyConfig);
    return settings is Map && settings['notifications'] != null;
  } catch (_) {
    return false;
  }
}

Future<void> configureAmplify() async {
  try {
    final auth = AmplifyAuthCognito();
    final api = AmplifyAPI(
      options: APIPluginOptions(modelProvider: ModelProvider.instance),
    );
    final storage = AmplifyStorageS3();
    await outputs.loadLibrary();
    final config = outputs.amplifyConfig;
    // The push plugin is added only where the backend has push. Added without its settings, Amplify.configure throws
    // a ConfigurationError, which is an Error and not an Exception: it used to escape this function and stop main()
    // before the first screen, so the iPhone app opened to a blank page against a backend without push (testing).
    final push = !kIsWeb && backendHasPush(config);
    await Amplify.addPlugins([auth, api, storage, if (push) AmplifyPushNotificationsPinpoint()]);
    await Amplify.configure(config);
    safePrint('Successfully configured');
  } catch (e) {
    // Everything, Errors included: a start-up that cannot reach its backend must still show a screen.
    safePrint('Error configuring Amplify: $e');
  }
}
