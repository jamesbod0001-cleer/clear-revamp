import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:result_dart/result_dart.dart';
import 'package:uuid/uuid.dart';

/// Preserve the identity bound to a pending code, including after a lost response or reload.
class SignupSession {
  SignupSession(this.auth, this.storage);
  final AuthRepository auth;
  final SecureStorageService storage;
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
      if (username != null && password != null) {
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
}
