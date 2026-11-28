import 'package:cleer_core/models/confirm_user_attribute_result/confirm_user_attribute_result.dart';
import 'dart:async';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_in_result/sign_in_result.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

const identity = AuthIdentity(
  userId: 'existing-user',
  identityId: 'identity',
  firstName: 'Test',
  lastName: 'Customer',
  phoneNumber: '+14695550123',
  email: 'test@example.com',
  isEmailVerified: true,
);

class _Storage extends SecureStorageService {
  _Storage() : super(const FlutterSecureStorage());
  String? temporary = 'stale-signup-password',
      hidden = 'unrelated-enrollment',
      verifiedUser;
  @override
  Future<String?> getTempPassword(String phone) async => temporary;
  @override
  Future<String?> getHiddenUsername(String phone) async => hidden;
  @override
  Future<String?> getVerifiedSignupUserId(String phone) async => verifiedUser;
  @override
  Future<void> saveVerifiedSignupUserId(String phone, String id) async {
    verifiedUser = id;
  }

  @override
  Future<void> deleteTempPassword(String phone) async {
    temporary = null;
  }

  @override
  Future<void> deleteHiddenUsername(String phone) async {
    hidden = null;
  }

  @override
  Future<void> clearSignupDelivery(String phone) async {
    verifiedUser = null;
  }

  @override
  Future<void> savePassport(AuthIdentity identity) async {}
  @override
  Future<String> installationId() async => 'test-installation';
}

class _Auth implements AuthRepository {
  final events = StreamController<AppAuthStatus>.broadcast(sync: true);
  bool confirmed = true;
  bool emailVerified = true;
  final confirmations = <String>[];
  final resends = <String>[];
  bool staleSession = false;
  int signOuts = 0;
  @override
  Stream<AppAuthStatus> get authStatus => events.stream;
  @override
  Future<ResultDart<bool, AuthFailure>> isSignedIn() async =>
      Success(staleSession);
  @override
  Future<ResultDart<void, AuthFailure>> signOut() async {
    signOuts++;
    staleSession = false;
    return Success.unit();
  }

  @override
  Future<ResultDart<AuthIdentity, AuthFailure>> getAuthIdentity() async =>
      Success(identity.copyWith(isEmailVerified: emailVerified));
  @override
  Future<ResultDart<SignInDomainResult, AuthFailure>> signInUser(
    SignInParams p,
  ) async {
    // Amplify refuses a sign-in while another account's session is still present.
    if (staleSession)
      return const Failure(AuthFailure.unknown(code: 'InvalidStateException'));
    if (!confirmed)
      return const Success(
        SignInDomainResult.confirmationRequired(
          destination: 't***@example.com',
          deliveryMedium: 'EMAIL',
        ),
      );
    events.add(AppAuthStatus.signedIn);
    return const Success(SignInDomainResult.success());
  }

  @override
  Future<ResultDart<SignUpDomainResult, AuthFailure>> confirmSignUp(
    ConfirmSignUpParams p,
  ) async {
    confirmations.add(p.identifier);
    confirmed = true;
    return const Success(SignUpDomainResult.success());
  }

  @override
  Future<ResultDart<CodeDeliveryDetails, AuthFailure>> resendSignUpCode(
    String id,
  ) async {
    resends.add(id);
    return Success(
      CodeDeliveryDetails(destination: 'email', deliveryMedium: 'EMAIL'),
    );
  }

  @override
  Future<ResultDart<ConfirmUserAttributeDomainResult, AuthFailure>>
  confirmEmailVerificationCode(String code) async {
    emailVerified = true;
    return const Success(ConfirmUserAttributeDomainResult.success());
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Users implements UserRepository {
  @override
  Future<ResultDart<User, DataFailure>> getOrCreateUserProfile(
    User user,
  ) async => Success(user);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Payments implements FlutterwaveRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Growth implements GrowthRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  Future<ProviderContainer> setup(_Auth auth, _Storage storage) async {
    final c = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        userRepositoryProvider.overrideWithValue(_Users()),
        secureStorageServiceProvider.overrideWithValue(storage),
        flutterwaveRepositoryProvider.overrideWithValue(_Payments()),
        growthRepositoryProvider.overrideWithValue(_Growth()),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(auth.events.close);
    c.listen(authUseCaseProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return c;
  }

  test(
    'password login ignores stale enrollment and does not race Hub into password setup',
    () async {
      final auth = _Auth(), storage = _Storage();
      final c = await setup(auth, storage);
      final result = await c
          .read(authUseCaseProvider.notifier)
          .signIn(
            const SignInParams(
              identifier: 'test@example.com',
              password: 'existing-password',
            ),
          );
      expect(result.getOrThrow(), isA<SignInSuccess>());
      final state = c.read(authUseCaseProvider).value as SignedIn;
      expect(state.isRegistrationComplete, true);
      expect(state.requiresPasswordSetup, false);
      expect(storage.temporary, isNull);
      expect(storage.hidden, isNull);
    },
  );
  test(
    'login confirmation uses its own identifier, not a stale signup username',
    () async {
      final auth = _Auth()..confirmed = false, storage = _Storage();
      final c = await setup(auth, storage);
      final vm = c.read(authUseCaseProvider.notifier);
      await vm.signIn(
        const SignInParams(
          identifier: 'test@example.com',
          password: 'existing-password',
        ),
      );
      await vm.resendSignUpCode('test@example.com');
      await vm.confirmSignUp(
        const ConfirmSignUpParams(
          identifier: 'test@example.com',
          confirmationCode: '123456',
        ),
      );
      expect(auth.confirmations, ['test@example.com']);
      expect(auth.resends, ['test@example.com']);
      expect(
        (await vm.beginVerifiedRegistration('test@example.com')).isSuccess(),
        true,
      );
      expect(
        (c.read(authUseCaseProvider).value as SignedIn).requiresPasswordSetup,
        false,
      );
    },
  );
  test(
    'confirmed email updates the published auth identity without a client verification write',
    () async {
      final auth = _Auth()..emailVerified = false;
      final c = await setup(auth, _Storage());
      final vm = c.read(authUseCaseProvider.notifier);
      await vm.signIn(
        const SignInParams(
          identifier: 'test@example.com',
          password: 'password',
        ),
      );
      expect(
        c
            .read(authUseCaseProvider)
            .value!
            .currentUserAuthIdentity!
            .isEmailVerified,
        false,
      );
      final result = await vm.confirmEmailVerificationCode('123456');
      expect(result.isSuccess(), true);
      expect(
        c
            .read(authUseCaseProvider)
            .value!
            .currentUserAuthIdentity!
            .isEmailVerified,
        true,
      );
      expect(
        c
            .read(authUseCaseProvider)
            .value!
            .currentUserAuthIdentity!
            .isPhoneVerified,
        false,
      );
    },
  );
  test(
    'an accepted code continues signup even when another account is still signed in',
    () async {
      final auth = _Auth()..staleSession = true, storage = _Storage();
      final c = await setup(auth, storage);
      final result = await c
          .read(authUseCaseProvider.notifier)
          .beginVerifiedRegistration('+14695550123');
      expect(result.isSuccess(), true);
      expect(auth.signOuts, 1);
      expect(storage.verifiedUser, 'existing-user');
    },
  );
  test(
    'an unconfirmed account is reported as not confirmed, not as a finished signup',
    () async {
      final auth = _Auth()..confirmed = false, storage = _Storage();
      final c = await setup(auth, storage);
      final result = await c
          .read(authUseCaseProvider.notifier)
          .beginVerifiedRegistration('+14695550123');
      final failure = result.exceptionOrNull();
      expect(failure, isA<UnknownAuthFailure>());
      expect((failure as UnknownAuthFailure).code, 'SIGNUP_NOT_CONFIRMED');
      expect(storage.verifiedUser, isNull);
    },
  );
  test(
    'password login replaces a leftover session instead of failing',
    () async {
      final auth = _Auth()..staleSession = true, storage = _Storage();
      final c = await setup(auth, storage);
      final result = await c
          .read(authUseCaseProvider.notifier)
          .signIn(
            const SignInParams(
              identifier: 'test@example.com',
              password: 'existing-password',
            ),
          );
      expect(result.getOrThrow(), isA<SignInSuccess>());
      expect(auth.signOuts, 1);
    },
  );
  test(
    'login confirmation that is still unconfirmed reports it, so the screen can say a new code was sent',
    () async {
      final auth = _Auth()..confirmed = false, storage = _Storage();
      final c = await setup(auth, storage);
      final vm = c.read(authUseCaseProvider.notifier);
      await vm.signIn(
        const SignInParams(
          identifier: 'test@example.com',
          password: 'existing-password',
        ),
      );
      final result = await vm.beginVerifiedRegistration('test@example.com');
      expect(
        (result.exceptionOrNull() as UnknownAuthFailure).code,
        'SIGNUP_NOT_CONFIRMED',
      );
    },
  );
}
