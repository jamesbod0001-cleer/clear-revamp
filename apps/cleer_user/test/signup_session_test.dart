import 'dart:async';
import 'package:cleer/domain/services/signup_session.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

class _Storage extends SecureStorageService {
  _Storage() : super(const FlutterSecureStorage());
  final usernames = <String, String>{}, passwords = <String, String>{};
  @override
  Future<String?> getHiddenUsername(String phone) async => usernames[phone];
  @override
  Future<String?> getTempPassword(String phone) async => passwords[phone];
  @override
  Future<void> saveHiddenUsername(String phone, String value) async {
    usernames[phone] = value;
  }

  @override
  Future<void> saveTempPassword(String phone, String value) async {
    passwords[phone] = value;
  }
}

class _Repo implements AuthRepository {
  final signups = <SignUpParams>[], resends = <String>[];
  bool rejectResend = false;
  Completer<void>? pending;
  @override
  Future<ResultDart<SignUpDomainResult, AuthFailure>> signUpUser(
    SignUpParams p,
  ) async {
    signups.add(p);
    if (pending != null) await pending!.future;
    return const Success(
      SignUpDomainResult.confirmationRequired(
        destination: '+1***0123',
        deliveryMedium: 'SMS',
      ),
    );
  }

  @override
  Future<ResultDart<CodeDeliveryDetails, AuthFailure>> resendSignUpCode(
    String id,
  ) async {
    resends.add(id);
    return rejectResend
        ? const Failure(AuthFailure.networkException())
        : Success(
            CodeDeliveryDetails(
              destination: '+1***0123',
              deliveryMedium: 'SMS',
            ),
          );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const p = SignUpParams(
  firstName: 'Pending',
  lastName: 'Verification',
  phoneNumber: '+14695550123',
  email: 'test@example.com',
  otpChannel: 'SMS',
);
void main() {
  test(
    'a retry and new session reuse the pending Cognito username instead of issuing a competing account',
    () async {
      final auth = _Repo(), storage = _Storage();
      await SignupSession(auth, storage).start(p);
      final username = storage.usernames[p.phoneNumber],
          password = storage.passwords[p.phoneNumber];
      await SignupSession(auth, storage).start(p);
      expect(auth.signups, hasLength(1));
      expect(auth.resends, [username]);
      expect(storage.usernames[p.phoneNumber], username);
      expect(storage.passwords[p.phoneNumber], password);
    },
  );
  test(
    'a resend failure cannot overwrite the identity associated with an emailed or texted code',
    () async {
      final auth = _Repo(), storage = _Storage();
      await SignupSession(auth, storage).start(p);
      final username = storage.usernames[p.phoneNumber];
      auth.rejectResend = true;
      final result = await SignupSession(auth, storage).start(p);
      expect(result.isError(), true);
      expect(auth.signups, hasLength(1));
      expect(storage.usernames[p.phoneNumber], username);
    },
  );
  test(
    'double submissions create only one account and one temporary password',
    () async {
      final auth = _Repo()..pending = Completer<void>();
      final storage = _Storage();
      final session = SignupSession(auth, storage);
      final first = session.start(p), second = session.start(p);
      auth.pending!.complete();
      await Future.wait([first, second]);
      expect(auth.signups, hasLength(1));
      expect(auth.resends, isEmpty);
      expect(storage.passwords, hasLength(1));
    },
  );
  test(
    'a saved sign-up whose account has gone starts a new one instead of trusting a fake "code sent"',
    () async {
      final auth = _Repo(), storage = _Storage();
      await SignupSession(auth, storage).start(p);
      final old = storage.usernames[p.phoneNumber];
      final checked = <String>[];
      await SignupSession(auth, storage, stillPending: (u) async {
        checked.add(u);
        return false;
      }).start(p);
      expect(checked, [old]);
      expect(auth.resends, isEmpty);
      expect(auth.signups, hasLength(2));
      expect(storage.usernames[p.phoneNumber], isNot(old));
    },
  );
  test(
    'a saved sign-up still waiting for its code is resent, not replaced',
    () async {
      final auth = _Repo(), storage = _Storage();
      await SignupSession(auth, storage).start(p);
      final old = storage.usernames[p.phoneNumber];
      await SignupSession(auth, storage, stillPending: (_) async => true).start(p);
      expect(auth.resends, [old]);
      expect(auth.signups, hasLength(1));
      expect(storage.usernames[p.phoneNumber], old);
    },
  );
  test(
    'when the server cannot tell, the saved sign-up is kept and its code resent',
    () async {
      for (final check in <PendingSignupCheck>[
        (_) async => null,
        (_) async => throw Exception('offline'),
      ]) {
        final auth = _Repo(), storage = _Storage();
        await SignupSession(auth, storage).start(p);
        final old = storage.usernames[p.phoneNumber];
        await SignupSession(auth, storage, stillPending: check).start(p);
        expect(auth.resends, [old]);
        expect(auth.signups, hasLength(1));
        expect(storage.usernames[p.phoneNumber], old);
      }
    },
  );
}
