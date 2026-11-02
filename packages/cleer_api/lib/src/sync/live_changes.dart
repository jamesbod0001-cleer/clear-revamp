import 'dart:async';
import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../services/amplify_providers.dart';

class LiveChangesService {
  LiveChangesService(this.api);
  final APICategory api;
  Stream<Map<String, dynamic>> watch() {
    late StreamController<Map<String, dynamic>> controller;
    StreamSubscription<GraphQLResponse<String>>? subscription;
    controller = StreamController(onListen: () {
      try {
        subscription = api.subscribe(GraphQLRequest<String>(
          document: 'subscription Live { onCreateLiveChange { id kind entityId agreementId createdAt } }',
          authorizationMode: APIAuthorizationType.userPools,
        ), onEstablished: () { if (!controller.isClosed) controller.add({'kind': 'RECONNECTED'}); }).listen((event) {
          if (controller.isClosed) return;
          try {
            if (event.errors.isNotEmpty) { controller.addError(StateError('Live updates interrupted')); return; }
            if (event.data == null) return;
            final value = (jsonDecode(event.data!) as Map)['onCreateLiveChange'];
            if (value is Map) controller.add(Map<String, dynamic>.from(value));
          } catch (e, st) { if (!controller.isClosed) controller.addError(e, st); }
        }, onError: (Object e, StackTrace st) { if (!controller.isClosed) controller.addError(e, st); }, onDone: () { if (!controller.isClosed) controller.close(); });
      } catch (e, st) { controller.addError(e, st); }
    }, onCancel: () => subscription?.cancel());
    return controller.stream;
  }
}
final liveChangesServiceProvider = Provider((ref) => LiveChangesService(ref.watch(amplifyAPIProvider)));
