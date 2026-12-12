import 'dart:async';

import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hooks_riverpod/hooks_riverpod.dart';

final liveChangesProvider = StreamProvider<Map<String, dynamic>>((ref) {
  if (ref.watch(guestModeProvider) || ref.watch(authUseCaseProvider.select((a) => a.value?.currentUserAuthIdentity?.userId)) == null) return const Stream.empty();
  return ref.watch(liveChangesServiceProvider).watch().map((event) {
    if (!_serverChanged.isClosed) _serverChanged.add(event);
    return event;
  });
});

/// Every change the server pushes, for [rereadOnChange]. Fed by [liveChangesProvider], which the signed-in app keeps open.
final _serverChanged = StreamController<Map<String, dynamic>>.broadcast();

/// For tests: a change arriving from the server.
@visibleForTesting
void serverChangedForTest(Map<String, dynamic> event) => _serverChanged.add(event);

/// For something a screen reads once and that the server can change behind it (cancel choices, a refund's progress,
/// money on its way, a shop's links). It is read again:
///   - when the server pushes a change, or the live connection comes back after a drop;
///   - when this device changes a deal ([dealTouched]).
/// With [agreementId], only changes to that deal count. Changes that arrive together cause one read
/// ([CleerRules.rereadWait]). Nothing is read on a timer, so an idle screen uses no data, and a read is only tried
/// when a push has just shown the connection is working.
void rereadOnChange(Ref ref, {String? agreementId}) {
  Timer? wait;
  void soon() => wait ??= Timer(CleerRules.rereadWait, () {
        wait = null;
        ref.invalidateSelf();
      });
  final touched = _dealTouched.stream.listen((id) {
    if (agreementId == null || id == agreementId) soon();
  });
  final pushed = _serverChanged.stream.listen((event) {
    if (agreementId == null || event['kind'] == 'RECONNECTED' || event['agreementId'] == agreementId || event['entityId'] == agreementId) soon();
  });
  ref.onDispose(() {
    wait?.cancel();
    touched.cancel();
    pushed.cancel();
  });
}

final _dealTouched = StreamController<String>.broadcast();

/// Call after this device changes a deal (a delivery step, a dispute step, a release). Every open screen about that
/// deal re-reads at once, instead of waiting for the server's change event or the once-a-minute safety net: without
/// it the deal page could still show the old stage after the delivery page had moved on.
void dealTouched(String agreementId) {
  if (!_dealTouched.isClosed) _dealTouched.add(agreementId);
}

/// Live change events (and every reconnect) trigger an immediate re-read. The timer is only a safety net for a
/// missed event. While the live connection is up it re-reads at most once every [CleerRules.liveSafetyNetConnected];
/// only when the connection is down does it fall back to once every [CleerRules.liveSafetyNet]. Polling on a timer
/// while changes are being pushed costs customers mobile data for nothing.
LiveRefreshController attachLiveRefresh(Ref ref, Future<void> Function() refresh, {String? agreementId, Duration interval = CleerRules.liveSafetyNet, void Function(Object, StackTrace)? onError}) {
  bool live() {
    try {
      return ref.read(liveChangesServiceProvider).connected;
    } catch (_) {
      return false;
    }
  }
  final controller = LiveRefreshController(refresh: refresh, interval: interval, onError: onError, isLive: live, liveInterval: CleerRules.liveSafetyNetConnected);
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
