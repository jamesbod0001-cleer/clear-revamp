import 'package:cleer/domain/services/email_signup_session.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

class _Storage extends SecureStorageService {
  _Storage() : super(const FlutterSecureStorage());
  Map<String, dynamic>? session;
  String? username, password;
  @override
  Future<Map<String, dynamic>?> getEmailSignupSession(String p) async =>
      session;
  @override
  Future<void> saveEmailSignupSession(String p, Map<String, dynamic> s) async {
    session = s;
  }

  @override
  Future<void> saveHiddenUsername(String p, String u) async {
    username = u;
  }

  @override
  Future<void> saveTempPassword(String p, String v) async {
    password = v;
  }
}

class _Repo implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> p,
  ) async {
    calls.add((kind, p));
    if (kind == 'emailSignupConfirm') {
      if (p['code'] != '123456')
        return const Failure(
          DataFailure.unknown(code: 'CodeMismatchException'),
        );
      return const Success(
        Box({
          'complete': true,
          'username': 'email-11111111-1111-4111-8111-111111111111',
          'password': 'Aa!VerifiedEmailBootstrapPassword',
        }),
      );
    }
    return const Success(
      Box({
        'complete': false,
        'destination': 't***@example.com',
        'deliveryMedium': 'EMAIL',
      }),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const p = SignUpParams(
  firstName: 'Pending',
  lastName: 'Verification',
  phoneNumber: '+14695550123',
  email: 'test@example.com',
  otpChannel: 'EMAIL',
);
void main() {
  test(
    'email request retries preserve the handle and do not install a login before proof',
    () async {
      final r = _Repo(), s = _Storage();
      final first = await EmailSignupSession(r, s).start(p);
      expect(first.getOrThrow(), isA<SignUpConfirmationRequired>());
      await EmailSignupSession(r, s).start(p);
      expect(r.calls[0].$2['handle'], r.calls[1].$2['handle']);
      expect(s.username, isNull);
      expect(s.password, isNull);
      expect(r.calls.every((c) => c.$1 == 'emailSignupStart'), true);
    },
  );
  test(
    'only successful email confirmation installs the server-owned login; resend stays on email',
    () async {
      final r = _Repo(), s = _Storage();
      final service = EmailSignupSession(r, s);
      await service.start(p);
      final wrong = await service.confirm(p.phoneNumber, '000000');
      expect(wrong.exceptionOrNull(), isA<CodeMismatchException>());
      expect(s.username, isNull);
      await service.resend(p.phoneNumber);
      expect(r.calls.last.$1, 'emailSignupResend');
      final confirmed = await service.confirm(p.phoneNumber, '123456');
      expect(confirmed.getOrThrow(), isA<SignUpSuccess>());
      expect(s.username, startsWith('email-'));
      expect(s.password, 'Aa!VerifiedEmailBootstrapPassword');
    },
  );
  test(
    'changed email starts a distinct session instead of binding its code to the old email',
    () async {
      final r = _Repo(), s = _Storage();
      final service = EmailSignupSession(r, s);
      await service.start(p);
      final first = s.session!['handle'];
      await service.start(p.copyWith(email: 'other@example.com'));
      expect(s.session!['handle'], isNot(first));
      expect(s.session!['email'], 'other@example.com');
    },
  );
  test(
    'an older verification screen cannot submit a code against a replacement email session',
    () async {
      final repo = _Repo(), storage = _Storage();
      final service = EmailSignupSession(repo, storage);
      await service.start(p);
      final original = storage.session!['handle'] as String;
      await service.start(p.copyWith(email: 'other@example.com'));
      final result = await service.confirm(
        p.phoneNumber,
        '123456',
        expectedHandle: original,
      );
      expect(
        result.exceptionOrNull(),
        const AuthFailure.unknown(code: 'SIGNUP_CONTACT_CHANGED'),
      );
      expect(repo.calls.where((c) => c.$1 == 'emailSignupConfirm'), isEmpty);
      expect(storage.password, isNull);
    },
  );
}
