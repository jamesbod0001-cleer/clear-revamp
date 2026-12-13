import 'dart:async';
import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../services/amplify_providers.dart';

class LiveChangesService {
  LiveChangesService(this.api);
  final APICategory api;
  /// True while the live connection is up: set when the server confirms it, cleared when it errors or ends. Screens
  /// use it to stop timer polling while changes are being pushed to them (sync/live_refresh.dart).
  bool connected = false;
  Stream<Map<String, dynamic>> watch() {
    late StreamController<Map<String, dynamic>> controller;
    StreamSubscription<GraphQLResponse<String>>? subscription;
    // Only a re-established connection can have missed events. The first connection opens while screens are
    // already loading, so signalling it made every screen download its data twice.
    var established = false;
    controller = StreamController(onListen: () {
      try {
        subscription = api.subscribe(GraphQLRequest<String>(
          document: 'subscription Live { onCreateLiveChange { id kind entityId agreementId createdAt } }',
          authorizationMode: APIAuthorizationType.userPools,
        ), onEstablished: () { connected = true; if (established && !controller.isClosed) controller.add({'kind': 'RECONNECTED'}); established = true; }).listen((event) {
          if (controller.isClosed) return;
          try {
            if (event.errors.isNotEmpty) { connected = false; controller.addError(StateError('Live updates interrupted')); return; }
            if (event.data == null) return;
            final value = (jsonDecode(event.data!) as Map)['onCreateLiveChange'];
            if (value is Map) controller.add(Map<String, dynamic>.from(value));
          } catch (e, st) { if (!controller.isClosed) controller.addError(e, st); }
        }, onError: (Object e, StackTrace st) { connected = false; if (!controller.isClosed) controller.addError(e, st); }, onDone: () { connected = false; if (!controller.isClosed) controller.close(); });
      } catch (e, st) { connected = false; controller.addError(e, st); }
    }, onCancel: () { connected = false; subscription?.cancel(); });
    return controller.stream;
  }
}
final liveChangesServiceProvider = Provider((ref) => LiveChangesService(ref.watch(amplifyAPIProvider)));
