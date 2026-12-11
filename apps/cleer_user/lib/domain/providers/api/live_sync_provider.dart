import 'dart:async';

import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final liveChangesProvider = StreamProvider<Map<String, dynamic>>((ref) {
  if (ref.watch(guestModeProvider) || ref.watch(authUseCaseProvider.select((a) => a.value?.currentUserAuthIdentity?.userId)) == null) return const Stream.empty();
  return ref.watch(liveChangesServiceProvider).watch();
});

final _dealTouched = StreamController<String>.broadcast();

/// Call after this device changes a deal (a delivery step, a dispute step, a release). Every open screen about that
/// deal re-reads at once, instead of waiting for the server's change event or the once-a-minute safety net: without
/// it the deal page could still show the old stage after the delivery page had moved on.
void dealTouched(String agreementId) {
  if (!_dealTouched.isClosed) _dealTouched.add(agreementId);
}

/// Live change events (and every reconnect) trigger an immediate re-read. The timer is only a safety net for a
/// missed event, so it runs once a minute: polling every few seconds costs customers mobile data for nothing.
LiveRefreshController attachLiveRefresh(Ref ref, Future<void> Function() refresh, {String? agreementId, Duration interval = const Duration(seconds: 60), void Function(Object, StackTrace)? onError}) {
  final controller = LiveRefreshController(refresh: refresh, interval: interval, onError: onError);
  final lifecycle = LiveRefreshLifecycle(controller);
  ref.onDispose(lifecycle.dispose); ref.onCancel(lifecycle.pause); ref.onResume(lifecycle.resume);
  // This device's own changes: the deal's screens re-read now; lists (no one deal) re-read after the usual short wait.
  final touched = _dealTouched.stream.listen((id) {
    if (agreementId == null) { controller.notify(); } else if (id == agreementId) { controller.request(); }
  });
  ref.onDispose(touched.cancel);
  ref.listen(liveChangesProvider, (_, next) {
    final event = next.value;
    if (event != null && (agreementId == null || event['kind'] == 'RECONNECTED' || event['agreementId'] == agreementId || event['entityId'] == agreementId)) controller.notify();
  });
  return controller;
}
