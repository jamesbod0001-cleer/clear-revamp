import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:result_dart/result_dart.dart';
import 'package:uuid/uuid.dart';

/// Whether the saved sign-up [username] is still waiting for its code: true or false from the server, null when it
/// can't tell (no connection, or a server without the check).
typedef PendingSignupCheck = Future<bool?> Function(String username);

/// Preserve the identity bound to a pending code, including after a lost response or reload.
class SignupSession {
  SignupSession(this.auth, this.storage, {this.stillPending});
  final AuthRepository auth;
  final SecureStorageService storage;

  /// Cognito hides whether an account exists: a resend for a saved sign-up whose account has gone answers "sent" to a
  /// made-up number and sends nothing. This asks the server first, so a gone account starts a new sign-up instead.
  final PendingSignupCheck? stillPending;
  final _running =
      <String, Future<ResultDart<SignUpDomainResult, AuthFailure>>>{};

  Future<ResultDart<SignUpDomainResult, AuthFailure>> start(
    SignUpParams params,
  ) {
    final key = params.phoneNumber;
    final current = _running[key];
    if (current != null) return current;
    final future = _start(params);
    _running[key] = future;
    future.whenComplete(() {
      if (identical(_running[key], future)) _running.remove(key);
    });
    return future;
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>> _start(
    SignUpParams params,
  ) async {
    try {
      final username = await storage.getHiddenUsername(params.phoneNumber);
      final password = await storage.getTempPassword(params.phoneNumber);
      // Only a definite "no" replaces the saved sign-up; when the server can't tell, the resend goes ahead as before.
      final gone = username != null && password != null && await _pending(username) == false;
      if (username != null && password != null && !gone) {
        final resent = await auth.resendSignUpCode(username);
        if (resent.isSuccess()) {
          final d = resent.getOrThrow();
          return Success(
            SignUpDomainResult.confirmationRequired(
              destination: d.destination ?? '',
              deliveryMedium: d.deliveryMedium ?? 'SMS',
            ),
          );
        }
        // Only a confirmed missing identity permits a replacement. Delivery/network errors retain it.
        if (resent.exceptionOrNull() is! UserNotFoundException)
          return Failure(resent.exceptionOrNull()!);
      }
      final nextUsername = const Uuid().v4();
      final nextPassword = PasswordGenerator.generateSecureTempPassword();
      await storage.saveTempPassword(params.phoneNumber, nextPassword);
      await storage.saveHiddenUsername(params.phoneNumber, nextUsername);
      return await auth.signUpUser(
        params.copyWith(username: nextUsername, password: nextPassword),
      );
    } catch (_) {
      return const Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_ERROR'));
    }
  }

  Future<bool?> _pending(String username) async {
    final check = stillPending;
    if (check == null) return null;
    try {
      return await check(username);
    } catch (_) {
      return null;
    }
  }
}
