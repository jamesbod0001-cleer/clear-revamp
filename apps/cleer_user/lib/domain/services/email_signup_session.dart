import 'dart:math';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:result_dart/result_dart.dart';

/// The backend sends a native Cognito email-attribute code. It never confirms a phone challenge.
class EmailSignupSession {
  EmailSignupSession(this.repo, this.storage);
  final GrowthRepository repo;
  final SecureStorageService storage;
  final _running =
      <String, Future<ResultDart<SignUpDomainResult, AuthFailure>>>{};
  Future<Map<String, dynamic>> _call(
    String kind,
    Map<String, dynamic> input,
  ) async {
    final r = (await repo.publicLookup(kind, input)).getOrThrow();
    final v = r is Box ? r.v : r;
    return Map<String, dynamic>.from(v as Map);
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>> start(SignUpParams p) {
    final key = '${p.phoneNumber}:${p.email?.trim().toLowerCase()}';
    if (_running[key] case final current?) return current;
    final task = _start(p);
    _running[key] = task;
    task.whenComplete(() {
      if (identical(_running[key], task)) _running.remove(key);
    });
    return task;
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>> _start(
    SignUpParams p,
  ) async {
    try {
      final email = p.email?.trim().toLowerCase() ?? '';
      var session = await storage.getEmailSignupSession(p.phoneNumber);
      if (session == null ||
          session['email'] != email ||
          DateTime.tryParse(
                session['expiresAt'] as String? ?? '',
              )?.isBefore(DateTime.now()) !=
              false) {
        final random = Random.secure();
        session = {
          'email': email,
          'handle': List.generate(
            32,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join(),
          'expiresAt': DateTime.now()
              .add(const Duration(minutes: 10))
              .toUtc()
              .toIso8601String(),
        };
        // Persist before sending, so a lost response cannot replace the pending identity.
        await storage.saveEmailSignupSession(p.phoneNumber, session);
      }
      return Success(
        await _result(
          p.phoneNumber,
          await _call('emailSignupStart', {
            'handle': session['handle'],
            'phone': p.phoneNumber,
            'email': email,
          }),
        ),
      );
    } catch (e) {
      return Failure(_failure(e));
    }
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>> confirm(
    String phone,
    String code, {
    String? expectedHandle,
  }) async {
    try {
      final session = await storage.getEmailSignupSession(phone);
      if (session == null)
        return const Failure(
          AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'),
        );
      if (expectedHandle != null && session['handle'] != expectedHandle) {
        return const Failure(
          AuthFailure.unknown(code: 'SIGNUP_CONTACT_CHANGED'),
        );
      }
      return Success(
        await _result(
          phone,
          await _call('emailSignupConfirm', {
            'handle': session['handle'],
            'code': code.trim(),
          }),
        ),
      );
    } catch (e) {
      return Failure(_failure(e));
    }
  }

  Future<ResultDart<void, AuthFailure>> resend(String phone) async {
    try {
      final session = await storage.getEmailSignupSession(phone);
      if (session == null)
        return const Failure(
          AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'),
        );
      await _result(
        phone,
        await _call('emailSignupResend', {'handle': session['handle']}),
      );
      return Success.unit();
    } catch (e) {
      return Failure(_failure(e));
    }
  }

  Future<SignUpDomainResult> _result(
    String phone,
    Map<String, dynamic> r,
  ) async {
    if (r['complete'] == true) {
      final username = r['username'], password = r['password'];
      if (username is! String ||
          !username.startsWith('email-') ||
          password is! String ||
          password.length < 20)
        throw StateError('Invalid signup handoff');
      await storage.saveTempPassword(phone, password);
      await storage.saveHiddenUsername(phone, username);
      return const SignUpDomainResult.success();
    }
    return SignUpDomainResult.confirmationRequired(
      destination: r['destination'] as String,
      deliveryMedium: 'EMAIL',
    );
  }

  AuthFailure _failure(Object e) {
    String? code;
    try {
      code = (e as dynamic).code as String?;
    } catch (_) {}
    try {
      code ??= (e as dynamic).message as String?;
    } catch (_) {}
    if (code?.contains('CodeMismatchException') == true)
      return const AuthFailure.codeMismatchException();
    if (code?.contains('ExpiredCodeException') == true)
      return const AuthFailure.expiredCodeException();
    if (code?.contains('LimitExceededException') == true ||
        code?.contains('TooManyRequestsException') == true)
      return const AuthFailure.unknown(code: 'SIGNUP_RATE_LIMITED');
    if (code?.contains('AliasExistsException') == true ||
        code?.contains('SIGNUP_CONTACT_REGISTERED') == true)
      return const AuthFailure.unknown(code: 'EMAIL_ALREADY_REGISTERED');
    const known = [
      'SIGNUP_SESSION_EXPIRED',
      'SIGNUP_CONTACT_CHANGED',
      'SIGNUP_REQUEST_IN_PROGRESS',
      'SIGNUP_RATE_LIMITED',
      'SIGNUP_ATTEMPTS_EXCEEDED',
      'SIGNUP_RESEND_COOLDOWN',
      'SIGNUP_EMAIL_UNAVAILABLE',
      'SIGNUP_EMAIL_THROWAWAY',
    ];
    return AuthFailure.unknown(
      code: known.firstWhere(
        (c) => code?.contains(c) == true,
        orElse: () => 'SIGNUP_EMAIL_UNAVAILABLE',
      ),
    );
  }
}
