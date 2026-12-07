import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class AuthRepo implements AuthRepository {
  bool reject = false, crash = false;
  int signouts = 0;
  @override
  Stream<AppAuthStatus> get authStatus => const Stream.empty();
  @override
  Future<ResultDart<bool, AuthFailure>> isSignedIn() async =>
      const Success(false);
  @override
  Future<ResultDart<void, AuthFailure>> signOut() async {
    signouts++;
    if (crash) throw StateError('network');
    return reject
        ? const Failure(AuthFailure.networkException())
        : const Success(unit);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Users implements UserRepository {
  final cleaned = <String>[];
  @override
  Future<ResultDart<User, DataFailure>> updateDeviceToken(
    String id,
    String? token,
  ) async {
    expect(token, isNull);
    cleaned.add(id);
    return const Success(SampleData.guestUser);
  }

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
  @override
  Future<void> clearPassport() async {}
}

class SeededAuth extends AuthUseCase {
  void seed() => state = const AsyncData(
    AuthState.signedIn(
      identity: AuthIdentity(
        userId: 'customer',
        identityId: 'identity',
        firstName: 'Test',
        lastName: 'Customer',
        phoneNumber: '+14695550123',
      ),
    ),
  );
}

void main() {
  for (final mode in ['success', 'failure', 'exception'])
    test(
      'signout $mode cleans captured device identity and does not leave loading state',
      () async {
        final repo = AuthRepo()
          ..reject = mode == 'failure'
          ..crash = mode == 'exception';
        final users = Users();
        final auth = SeededAuth();
        final c = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            userRepositoryProvider.overrideWithValue(users),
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
        if (mode == 'exception') {
          await expectLater(auth.signOut(), throwsStateError);
        } else {
          await auth.signOut();
        }
        expect(users.cleaned, ['customer']);
        expect(repo.signouts, 1);
        expect(c.read(authUseCaseProvider).isLoading, false);
        expect(
          c.read(authUseCaseProvider).value?.isAuthenticated,
          mode != 'success',
        );
      },
    );
}
