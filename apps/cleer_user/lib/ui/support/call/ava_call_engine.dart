import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'ava_call_io.dart' if (dart.library.js_interop) 'ava_call_web.dart' as impl;

/// Talk to Ava: a live voice call with the voice agent. The audio runs in the browser (web/ava_call.js); phones and
/// browsers that can't do it report [supported] false and the app simply doesn't offer the call.
abstract class AvaCallEngine {
  bool get supported;

  /// Opens the microphone and connects. [onEvent] gets `state` (connecting, listening, hearing, checking, speaking),
  /// `you` and `ava` (what was said), `action` (a results button) and, once, `ended` with the reason.
  Future<void> start({
    required String url,
    required Map<String, dynamic> session,
    required void Function(String type, String data) onEvent,
    required Future<String> Function(String name, String arguments) runTool,
  });
  void stop();
}

final avaCallEngineProvider = Provider<AvaCallEngine>((ref) => impl.createAvaCallEngine());

/// What the server said no with, in words the customer can read.
class AvaCallRefused implements Exception {
  const AvaCallRefused(this.code, this.message);
  final String code, message;
}

/// The server side of a call (shared/ava-call.ts): `call.status`, `call.start`, `call.tool`.
typedef AvaCallServer = Future<Map<String, dynamic>> Function(String action, [Map<String, dynamic> body]);

final avaCallServerProvider = Provider<AvaCallServer>((ref) => (action, [body = const {}]) async {
      final response = await Amplify.API
          .mutate(
            request: GraphQLRequest<String>(
              document: r'mutation AvaCall($agent: String!, $prompt: String!) { askAvaAgent(agent: $agent, prompt: $prompt) }',
              variables: {'agent': action, 'prompt': jsonEncode(body)},
              authorizationMode: APIAuthorizationType.userPools,
            ),
          )
          .response;
      if (response.errors.isNotEmpty || response.data == null) {
        // Server refusals arrive as "CODE|A sentence for the customer."
        final parts = (response.errors.isEmpty ? '' : response.errors.first.message).split('|');
        throw AvaCallRefused(parts.first, parts.length > 1 ? parts.sublist(1).join('|') : '');
      }
      dynamic value = (jsonDecode(response.data!) as Map)['askAvaAgent'];
      for (var i = 0; value is String && i < 3; i++) {
        value = jsonDecode(value);
      }
      if (value is! Map) throw const AvaCallRefused('BAD_REPLY', '');
      return Map<String, dynamic>.from(value);
    });

/// Whether to offer the call at all: this device can do it and the server has it switched on. Asked once per visit.
final avaCallOfferedProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(avaCallEngineProvider).supported) return false;
  try {
    return (await ref.watch(avaCallServerProvider)('call.status'))['on'] == true;
  } catch (_) {
    return false;
  }
});
