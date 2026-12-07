import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/update_password_result/update_password_result.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

const phone = '+2348030000000';

class AuthRepo implements AuthRepository {
  int passwordChanges = 0;
  @override
  Stream<AppAuthStatus> get authStatus => const Stream.empty();
  @override
  Future<ResultDart<bool, AuthFailure>> isSignedIn() async =>
      const Success(false);
  @override
  Future<ResultDart<UpdatePasswordDomainResult, AuthFailure>> updatePassword(
    UpdatePasswordParams params,
  ) async {
    passwordChanges++;
    return const Success(UpdatePasswordDomainResult.success());
  }

  @override
  Future<ResultDart<AuthIdentity, AuthFailure>> getAuthIdentity() async =>
      const Failure(AuthFailure.networkException());

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Users implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Rails implements FlutterwaveRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Growth implements GrowthRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Storage extends SecureStorageService {
  Storage() : super(const FlutterSecureStorage());
  String? temp = 'temporary';
  @override
  Future<String?> getTempPassword(String phoneNumber) async => temp;
  @override
  Future<void> deleteTempPassword(String phoneNumber) async => temp = null;
  @override
  Future<void> deleteHiddenUsername(String phoneNumber) async {}
  @override
  Future<void> clearSignupDelivery(String phone) async {}
}

class SeededAuth extends AuthUseCase {
  void seed() => state = const AsyncData(
    AuthState.signedIn(
      identity: AuthIdentity(
        userId: 'customer',
        identityId: 'identity',
        firstName: 'Test',
        lastName: 'Customer',
        phoneNumber: phone,
      ),
      isRegistrationComplete: false,
      requiresPasswordSetup: true,
    ),
  );
}

void main() {
  test(
    'a sync failure after the password is set does not strand the customer on Create password',
    () async {
      final repo = AuthRepo();
      final auth = SeededAuth();
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          userRepositoryProvider.overrideWithValue(Users()),
          flutterwaveRepositoryProvider.overrideWithValue(Rails()),
          growthRepositoryProvider.overrideWithValue(Growth()),
          secureStorageServiceProvider.overrideWithValue(Storage()),
          authUseCaseProvider.overrideWith(() => auth),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(authUseCaseProvider, (_, __) {});
      addTearDown(sub.close);
      await c.read(authUseCaseProvider.future);
      await Future<void>.delayed(Duration.zero);
      auth.seed();

      final first = await auth.confirmSignUpAndSetPassword(
        phoneNumber: phone,
        password: 'Str0ng!Passw0rd',
      );
      expect(first.isSuccess(), isTrue);
      final state = c.read(authUseCaseProvider).value as SignedIn;
      expect(state.requiresPasswordSetup, isFalse);

      auth.seed();
      final again = await auth.confirmSignUpAndSetPassword(
        phoneNumber: phone,
        password: 'Str0ng!Passw0rd',
      );
      expect(again.isSuccess(), isTrue);
      expect(repo.passwordChanges, 1);
      expect(
        (c.read(authUseCaseProvider).value as SignedIn).requiresPasswordSetup,
        isFalse,
      );
    },
  );
}
