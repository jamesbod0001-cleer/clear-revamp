import 'dart:async';

import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whether it is time to check the session again: never checked, or the last check is at least [every] old.
bool sessionCheckDue(DateTime? last, DateTime now, Duration every) => last == null || !now.isBefore(last.add(every));

/// What the sign-in service says when this device may no longer use the account: it was signed out from another
/// device (Signed-in devices), the account signed out everywhere, or the sign-in was withdrawn.
bool sessionEndedMessage(String message) =>
    RegExp(r'device does not exist|refresh token has been revoked|invalid refresh token|refresh token has expired|not authorized|user does not exist', caseSensitive: false)
        .hasMatch(message);

/// Asks the sign-in service to renew this device's sign-in now. False only when the service clearly refuses it; a
/// lost connection or an unclear answer counts as still signed in, so nobody is signed out by a bad network.
Future<bool> sessionStillValid() async {
  try {
    final session = await Amplify.Auth.fetchAuthSession(options: const FetchAuthSessionOptions(forceRefresh: true));
    if (!session.isSignedIn) return false;
    // Reading the tokens throws the reason when they could not be renewed.
    final tokens = session is CognitoAuthSession ? session.userPoolTokensResult.value : null;
    return tokens != null || session.isSignedIn;
  } on SignedOutException {
    return false;
  } on SessionExpiredException {
    return false;
  } on NetworkException {
    return true;
  } on AuthException catch (e) {
    return !(e is NotAuthorizedServiceException || e is UserNotFoundException || sessionEndedMessage(e.message));
  } catch (_) {
    return true;
  }
}

/// Signs this device out as soon as it finds its sign-in was ended elsewhere. Without it a device that was signed out
/// from "Signed-in devices" kept working until its hourly renewal failed. It checks when the app is reopened and every
/// [CleerRules.sessionRecheck] while it stays open.
class SessionGuard {
  SessionGuard(this._ref, {Future<bool> Function()? stillValid, Future<void> Function()? signOut, DateTime Function()? now})
      : _stillValid = stillValid ?? sessionStillValid,
        _signOut = signOut ?? (() async => Amplify.Auth.signOut()),
        _now = now ?? DateTime.now;

  final Ref _ref;
  final Future<bool> Function() _stillValid;
  final Future<void> Function() _signOut;
  final DateTime Function() _now;
  DateTime? _last;
  bool _busy = false;
  Timer? _timer;
  AppLifecycleListener? _listener;

  void start() {
    _listener = AppLifecycleListener(onShow: () => check(), onResume: () => check());
    _timer = Timer.periodic(CleerRules.sessionRecheck, (_) => check());
  }

  void dispose() {
    _timer?.cancel();
    _listener?.dispose();
  }

  /// Returns true when this device was found signed out and has now been signed out here too.
  Future<bool> check({bool force = false}) async {
    if (_busy || _ref.read(guestModeProvider)) return false;
    // Reopening the app twice in a row should not ask twice: one check per half minute is plenty.
    if (!force && !sessionCheckDue(_last, _now(), const Duration(seconds: 30))) return false;
    _busy = true;
    try {
      _last = _now();
      if (await _stillValid()) return false;
      await _signOut();
      return true;
    } catch (_) {
      return false;
    } finally {
      _busy = false;
    }
  }
}

final sessionGuardProvider = Provider<SessionGuard>((ref) {
  final guard = SessionGuard(ref)..start();
  ref.onDispose(guard.dispose);
  return guard;
});
