import 'package:cleer/domain/providers/account_recovery_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureCode, runPublic;
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/services/device_label.dart';
import 'package:cleer/domain/services/email_signup_session.dart';
import 'package:cleer/domain/services/sign_in_memory.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart'
    show sessionUnlockedProvider;
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart' hide SignedOutException;
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:cleer_core/models/confirm_user_attribute_result/confirm_user_attribute_result.dart';
import 'package:cleer_core/models/reset_password_result/reset_password_result.dart';
import 'package:cleer_core/models/sign_in_result/sign_in_result.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer_core/models/update_password_result/update_password_result.dart';
import 'package:cleer_core/models/update_user_attribute_result/update_user_attribute_result.dart';
import 'package:flutter/foundation.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:cleer/domain/services/signup_session.dart';

part 'auth_use_case.g.dart';

@Riverpod(keepAlive: true)
class AuthUseCase extends _$AuthUseCase {
  late final AuthRepository _authRepository;
  late final UserRepository _userRepository;
  late final FlutterwaveRepository _flutterwaveRepository;
  late final SecureStorageService _secureStorageService;
  bool _isProcessingRegistration = false;
  SignInParams? _pendingLogin;
  late final SignupSession _signupSession;
  late final EmailSignupSession _emailSignup;

  final _log = AmplifyLogger("AuthUseCase");

  StreamSubscription<AppAuthStatus>? _authStatusSub;

  @override
  FutureOr<AuthState> build() {
    _authRepository = ref.watch(authRepositoryProvider);
    _userRepository = ref.watch(userRepositoryProvider);
    _flutterwaveRepository = ref.watch(flutterwaveRepositoryProvider);
    _secureStorageService = ref.watch(secureStorageServiceProvider);
    final growth = ref.watch(growthRepositoryProvider);
    _signupSession = SignupSession(
      _authRepository,
      _secureStorageService,
      // Server check that a saved sign-up's account still exists (public-lookup `pendingSignup`).
      stillPending: (username) async {
        final r = await runPublic(growth, 'pendingSignup', {'username': username});
        final pending = r is Map ? r['pending'] : null;
        return pending is bool ? pending : null;
      },
    );
    _emailSignup = EmailSignupSession(
      growth,
      _secureStorageService,
    );

    _initialiseAuthStatus();
    _listenToAuthStateChanges();

    ref.onDispose(() {
      _authStatusSub?.cancel();
    });

    return AuthState.unknown();
  }

  Future<AuthState> _syncUserProfile({
    bool isCompilingRegistration = false,
    String flutterwaveCustomerId = kEmpty,
  }) async {
    final identityResult = await _authRepository.getAuthIdentity();

    return await identityResult.fold(
      (identity) async {
        _log.info('Current user auth identity: $identity');
        final needsPasswordSetup =
            await _secureStorageService.getTempPassword(identity.phoneNumber) !=
                null &&
            await _secureStorageService.getVerifiedSignupUserId(
                  identity.phoneNumber,
                ) ==
                identity.userId;
        final registrationPending =
            isCompilingRegistration || needsPasswordSetup;

        // Get (or create) the user from the DB
        final syncResult = await _userRepository.getOrCreateUserProfile(
          User(
            id: identity.userId,
            identityId: identity.identityId,
            firstName: identity.firstName,
            lastName: identity.lastName,
            phoneNumber: identity.phoneNumber,
            email: identity.email,
            isEmailVerified: identity.isEmailVerified, // New field
            flutterwaveCustomerId: flutterwaveCustomerId,
          ),
        );

        return await syncResult.fold(
          (userFromDb) async {
            await _keepQuickUnlockToItsOwner(identity.userId);
            return _finalizeSignIn(
              identity,
              userFromDb,
              registrationPending,
              needsPasswordSetup,
            );
          },
          (failure) {
            _log.error('Error syncing user profile', failure);
            // On network failure during profile sync, we still want to throw
            // so the caller can fall back to the Passport cache.
            throw failure;
          },
        );
      },
      (onFailure) {
        _log.error('Error getting auth identity: $onFailure');
        if (onFailure is NotAuthorizedServiceException ||
            onFailure is SignedOutException ||
            onFailure is UserNotFoundException ||
            onFailure.toString().contains('revoked')) {
          _log.info(
            'Session is invalid/revoked. Force redirecting to signedOut.',
          );

          _authRepository.signOut();

          return AuthState.signedOut();
        }

        // For network or unknown failures, throw so we can check the cache
        throw onFailure;
      },
    );
  }

  Future<void> _keepQuickUnlockToItsOwner(String userId) async {
    try {
      if (await ref.read(biometricServiceProvider).releaseIfNotOwner(userId)) {
        ref.invalidate(biometricEnabledProvider);
        await ref.read(biometricEnabledProvider.future);
      }
    } catch (_) {
      _log.warn('Quick unlock owner could not be checked.');
    }
  }

  AuthState _finalizeSignIn(
    AuthIdentity identity,
    User user,
    bool isCompilingRegistration,
    bool needsPasswordSetup,
  ) {
    _log.info('Successfully synced user profile');
    unawaited(
      _secureStorageService
          .installationId()
          .then((id) async {
            await ref.read(growthRepositoryProvider).action('registerDevice', {
              'installationId': id,
            });
          })
          .catchError((_) {
            _log.warn('Device-link signal could not be registered.');
          }),
    );

    // Save to Passport cache for offline access (Mobile only)
    if (!kIsWeb) {
      _secureStorageService.savePassport(identity);
    }

    // Error reports carry the account's opaque id only. Never the email, name or phone: main.dart turns
    // sendDefaultPii off, but that does not cover details set here by hand.
    Sentry.configureScope(
      (scope) => scope.setUser(SentryUser(id: identity.userId)),
    );
    return AuthState.signedIn(
      identity: identity,
      isRegistrationComplete: !isCompilingRegistration,
      requiresPasswordSetup: needsPasswordSetup,
    );
  }

  Future<void> _initialiseAuthStatus() async {
    _log.info('Initialising auth status');
    state = const AsyncValue.loading();

    state = await AsyncValue.guard(() async {
      try {
        final isSignedInResult = await _authRepository.isSignedIn().timeout(
          const Duration(seconds: 8),
        );
        final isSignedIn = isSignedInResult.getOrDefault(false);

        if (!isSignedIn) {
          _log.info('User is not signed in');
          return AuthState.signedOut();
        }

        _log.info('User is signed in');
        try {
          return await _syncUserProfile().timeout(const Duration(seconds: 5));
        } catch (e) {
          _log.warn('Network sync timed out or failed. Checking cache...', e);
          if (!kIsWeb) {
            try {
              final cachedIdentity = await _secureStorageService
                  .getCachedPassport()
                  .timeout(const Duration(seconds: 2));
              if (cachedIdentity != null) {
                _log.info('Entering app using cached Passport');
                return AuthState.signedIn(identity: cachedIdentity);
              }
            } catch (cacheError) {
              _log.warn('Cached Passport unavailable', cacheError);
            }
          }
          return AuthState.signedOut();
        }
      } catch (e) {
        _log.warn('Auth startup timed out or failed', e);
        if (!kIsWeb) {
          try {
            final cachedIdentity = await _secureStorageService
                .getCachedPassport()
                .timeout(const Duration(seconds: 2));
            if (cachedIdentity != null) {
              return AuthState.signedIn(identity: cachedIdentity);
            }
          } catch (_) {}
        }
        return AuthState.signedOut();
      }
    });
  }

  /// Runs the start-up check again after it failed (no connection while the profile was loading).
  Future<void> retryStartup() => _initialiseAuthStatus();

  void _listenToAuthStateChanges() {
    _authStatusSub?.cancel();
    _authStatusSub = _authRepository.authStatus.listen(
      (AppAuthStatus status) async {
        _log.info('Auth status changed: $status');
        switch (status) {
          case AppAuthStatus.signedIn:
            if (_isProcessingRegistration) {
              _log.info(
                'Ignoring stream-based sign-in because registration is in progress',
              );
              break;
            }
            state = const AsyncValue.loading();
            state = await AsyncValue.guard(() async {
              try {
                return await _syncUserProfile().timeout(
                  const Duration(seconds: 5),
                );
              } catch (e) {
                _log.warn('Auth Hub profile sync failed', e);
                if (!kIsWeb) {
                  try {
                    final cachedIdentity = await _secureStorageService
                        .getCachedPassport()
                        .timeout(const Duration(seconds: 2));
                    if (cachedIdentity != null) {
                      return AuthState.signedIn(identity: cachedIdentity);
                    }
                  } catch (_) {}
                }
                return AuthState.signedOut();
              }
            });
            break;
          case AppAuthStatus.signedOut:
            _log.info('User signed out');
            state = AsyncValue.data(AuthState.signedOut());
            break;
          case AppAuthStatus.sessionExpired:
            _log.info('User session expired');
            state = AsyncValue.data(AuthState.sessionExpired());
            break;
          case AppAuthStatus.userDeleted:
            _log.info('User account deleted');
            state = AsyncValue.data(AuthState.userDeleted());
            break;
          case AppAuthStatus.unknown:
            _log.info('Unknown auth status');
            state = AsyncValue.data(AuthState.unknown());
            break;
        }
      },
      onError: (error) {
        _log.error('Error listening to auth status', error);
      },
    );
  }

  Future<ResultDart<SignInDomainResult, AuthFailure>> signIn(
    SignInParams params,
  ) async {
    // Coordinate the Hub event with explicit login: stale enrollment data must
    // never turn a successful password login into a new-account journey.
    _isProcessingRegistration = true;
    _pendingLogin = null;
    try {
      // An explicit login replaces any leftover session (another account, or one the app already
      // treats as signed out); Amplify otherwise refuses the sign-in.
      if ((await _authRepository.isSignedIn()).getOrNull() == true) {
        await _authRepository.signOut();
      }
      final result = await _authRepository.signInUser(params);
      if (result.getOrNull() is SignInConfirmationRequired) {
        _pendingLogin = params;
      } else if (result.getOrNull() is SignInSuccess) {
        // Kept on the phone so "Forgot password" opens the way this person signs in (an email, for many abroad).
        unawaited(
          ref
              .read(signInMemoryProvider)
              .remember(email: params.identifier.contains('@')),
        );
        final identity = (await _authRepository.getAuthIdentity()).getOrThrow();
        await _secureStorageService.deleteTempPassword(identity.phoneNumber);
        await _secureStorageService.deleteHiddenUsername(identity.phoneNumber);
        await _secureStorageService.clearSignupDelivery(identity.phoneNumber);
        final signedIn = await _syncUserProfile();
        // A correct password is proof enough for this launch; quick unlock is only a shortcut for it.
        ref.read(sessionUnlockedProvider.notifier).unlock();
        state = AsyncData(signedIn);
        // Pausing promises "log in any time to resume", so a sign-in ends the pause.
        // The phone's own name goes with it, so Signed-in devices and a new sign-in alert can name this phone.
        unawaited(
          deviceLabel()
              .then((label) => ref.read(kycRepositoryProvider).accountAction('resume', {'onSignIn': true, if (label != null) 'deviceLabel': label}))
              .then<void>((_) {})
              .catchError(
                (_) => _log.warn('Could not check for a paused account.'),
              ),
        );
      }
      return result;
    } finally {
      _isProcessingRegistration = false;
    }
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>> signUp(
    SignUpParams params,
  ) async {
    _pendingLogin = null;
    final result = params.otpChannel == 'EMAIL'
        ? await _emailSignup.start(params)
        : await _signupSession.start(params);
    if (result.isSuccess()) {
      unawaited(
        ref
            .read(signInMemoryProvider)
            .remember(email: params.otpChannel == 'EMAIL'),
      );
      await _secureStorageService.saveSignupChannel(
        params.phoneNumber,
        params.otpChannel ?? 'SMS',
      );
    }
    if (params.otpChannel != 'WHATSAPP') return result;
    return result.fold(
      (r) => Success(
        r.when(
          success: () => const SignUpDomainResult.success(),
          confirmationRequired: (destination, _) =>
              SignUpDomainResult.confirmationRequired(
                destination: destination,
                deliveryMedium: 'WHATSAPP',
              ),
        ),
      ),
      (f) => Failure(f),
    );
  }

  Future<ResultDart<SignUpDomainResult, AuthFailure>>
  confirmEmailSignupChallenge(String phone, String code, String handle) =>
      _emailSignup.confirm(phone, code, expectedHandle: handle);

  Future<ResultDart<SignUpDomainResult, AuthFailure>> confirmSignUp(
    ConfirmSignUpParams params,
  ) async {
    if (_pendingLogin?.identifier == params.identifier) {
      return _authRepository.confirmSignUp(params);
    }
    if (await _secureStorageService.getSignupChannel(params.identifier) ==
        'EMAIL') {
      return _emailSignup.confirm(params.identifier, params.confirmationCode);
    }
    final hiddenUsername = await _secureStorageService.getHiddenUsername(
      params.identifier,
    );

    if (hiddenUsername == null)
      return const Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'));

    _log.info('Attempting to confirm sign up for UUID: $hiddenUsername');

    // Swap the identifier for the hidden username before sending it to the repo
    final realParams = params.copyWith(identifier: hiddenUsername);

    final result = await _authRepository.confirmSignUp(realParams);

    result.fold(
      (success) {
        // Keep the hidden identity until password setup completes, so onboarding remains resumable.
        _log.info(
          'Successfully confirmed sign up for user: ${params.identifier}',
        );
      },
      (failure) {
        _log.error(
          'Error confirming sign up for user: ${params.identifier}',
          failure,
        );
      },
    );
    return result;
  }

  /// Sign-up on a number that is already another account's sign-in, by someone who chose to start fresh on it.
  /// The server confirms the code and moves the sign-in to this new account; sign-up then carries on as usual.
  Future<ResultDart<SignUpDomainResult, AuthFailure>> confirmFreshStart(
    String phoneNumber,
    String code,
  ) async {
    final hiddenUsername = await _secureStorageService.getHiddenUsername(
      phoneNumber,
    );
    if (hiddenUsername == null)
      return const Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'));
    try {
      await ref.read(freshStartConfirmProvider)(hiddenUsername, code);
      return const Success(SignUpDomainResult.success());
    } catch (e) {
      return Failure(switch (failureCode(e)) {
        'CODE_MISMATCH' => AuthFailure.codeMismatchException(),
        'CODE_EXPIRED' => AuthFailure.expiredCodeException(),
        final String other => AuthFailure.unknown(code: other),
        null => const AuthFailure.unknown(code: 'FRESH_START_FAILED'),
      });
    }
  }

  Future<ResultDart<void, AuthFailure>> resendSignUpCode(
    String identifier,
  ) async {
    if (_pendingLogin?.identifier == identifier) {
      return _authRepository
          .resendSignUpCode(identifier)
          .then((r) => r.fold((_) => Success.unit(), (f) => Failure(f)));
    }
    if (await _secureStorageService.getSignupChannel(identifier) == 'EMAIL')
      return _emailSignup.resend(identifier);
    final hiddenUsername = await _secureStorageService.getHiddenUsername(
      identifier,
    );
    if (hiddenUsername == null)
      return const Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'));

    _log.info('Attempting to resend sign up code to UUID: $hiddenUsername');
    final result = await _authRepository.resendSignUpCode(hiddenUsername);
    result.fold(
      (success) {
        _log.info('Successfully resent sign up code to user: $identifier');
      },
      (failure) {
        _log.error(
          'Error resending sign up code to user: $identifier',
          failure,
        );
      },
    );
    return result;
  }

  /// The OTP is confirmed before we sign in with the device-held temporary password.
  /// This lets the protected ID/selfie step run before the customer chooses their password.
  Future<ResultDart<void, AuthFailure>> beginVerifiedRegistration(
    String phoneNumber,
  ) async {
    if (_pendingLogin?.identifier == phoneNumber) {
      final login = _pendingLogin!;
      final result = await signIn(login);
      if (result.getOrNull() is SignInSuccess) return Success.unit();
      // Still unconfirmed: Cognito has just sent a fresh code, which the screen tells the user.
      if (result.getOrNull() is SignInConfirmationRequired) {
        return const Failure(AuthFailure.unknown(code: 'SIGNUP_NOT_CONFIRMED'));
      }
      return Failure(
        result.exceptionOrNull() ??
            const AuthFailure.unknown(code: 'LOGIN_CONFIRMATION_INCOMPLETE'),
      );
    }
    _isProcessingRegistration = true;
    try {
      final temporary = await _secureStorageService.getTempPassword(
        phoneNumber,
      );
      if (temporary == null)
        return Failure(AuthFailure.unknown(code: 'SIGNUP_SESSION_EXPIRED'));
      final username =
          await _secureStorageService.getHiddenUsername(phoneNumber) ??
          phoneNumber;
      // A session left over from another account (common when testing several accounts in one
      // browser) makes Cognito refuse the new sign-in. The code is already used by now, so clear it first.
      if ((await _authRepository.isSignedIn()).getOrNull() == true) {
        await _authRepository.signOut();
      }
      final signedIn = await _authRepository.signInUser(
        SignInParams(identifier: username, password: temporary),
      );
      if (signedIn.isError()) {
        _log.error(
          'Verified signup could not sign in',
          signedIn.exceptionOrNull(),
        );
        return Failure(signedIn.exceptionOrNull()!);
      }
      if (signedIn.getOrNull() is! SignInSuccess) {
        _log.error(
          'Verified signup sign-in needs another step: ${signedIn.getOrNull()}',
        );
        return Failure(
          signedIn.getOrNull() is SignInConfirmationRequired
              ? const AuthFailure.unknown(code: 'SIGNUP_NOT_CONFIRMED')
              : const AuthFailure.unknown(code: 'SIGNUP_SETUP_FAILED'),
        );
      }
      final identity = (await _authRepository.getAuthIdentity()).getOrThrow();
      await _secureStorageService.saveVerifiedSignupUserId(
        phoneNumber,
        identity.userId,
      );
      state = AsyncValue.data(
        await _syncUserProfile(isCompilingRegistration: true),
      );
      return Success.unit();
    } catch (e) {
      _log.error('Verified signup setup failed', e);
      return Failure(AuthFailure.unknown(code: 'SIGNUP_SETUP_FAILED'));
    } finally {
      _isProcessingRegistration = false;
    }
  }

  Future<ResultDart<void, AuthFailure>> confirmSignUpAndSetPassword({
    required String phoneNumber,
    required String password,
    String? firstName,
    String? lastName,
  }) async {
    try {
      _isProcessingRegistration = true;

      final tempPass = await _secureStorageService.getTempPassword(phoneNumber);
      if (tempPass == null) {
        if (_passwordStepDone()) return Success.unit();
        return Failure(AuthFailure.unknown(code: 'PASSWORD_ALREADY_SET'));
      }

      if (firstName != null && lastName != null) {
        final identity = (await _authRepository.getAuthIdentity()).getOrThrow();
        final user = (await _userRepository.getUser(
          identity.userId,
        )).getOrThrow();
        final update = await _userRepository.updateUserProfile(
          user.copyWith(firstName: firstName, lastName: lastName),
        );
        if (update.isError())
          return Failure(AuthFailure.unknown(code: 'PROFILE_UPDATE_FAILED'));
      }

      _log.info('Attempting to confirm sign up for user: $phoneNumber');
      final authResult = await _authRepository.updatePassword(
        UpdatePasswordParams(oldPassword: tempPass, newPassword: password),
      );

      _log.info('Auth result: $authResult');
      return await authResult.fold(
        (success) async {
          await _secureStorageService.deleteTempPassword(phoneNumber);
          await _secureStorageService.deleteHiddenUsername(phoneNumber);
          await _secureStorageService.clearSignupDelivery(phoneNumber);

          try {
            final identityResult = await _authRepository.getAuthIdentity();

            return await identityResult.fold(
              (identity) async {
                final verifiedUser = (await _userRepository.getUser(
                  identity.userId,
                )).getOrNull();
                _log.info(
                  'Creating mandatory Flutterwave customer for: ${identity.userId}',
                );
                final customerResult = await _flutterwaveRepository
                    .createCustomer(
                      params: CreateCustomerParams(
                        firstName:
                            verifiedUser?.firstName ?? identity.firstName,
                        lastName: verifiedUser?.lastName ?? identity.lastName,
                        phoneNumber: phoneNumber,
                      ),
                      userId: identity.userId,
                    );

                return await customerResult.fold(
                  (customer) async {
                    _log.info(
                      'Successfully created mandatory Flutterwave customer for: ${identity.userId}',
                    );
                    final newState = await _syncUserProfile(
                      isCompilingRegistration: true,
                      flutterwaveCustomerId: customer.id, // Passing the ID
                    );
                    _log.info('New state: $newState');
                    state = AsyncValue.data(newState);
                    return Success.unit();
                  },
                  // Map PaymentFailure to AuthFailure if necessary
                  (paymentFailure) async {
                    // The account is already created. The customer is created again when they first pay.
                    _log.error(
                      'Flutterwave customer creation failed; will retry at first payment.',
                      paymentFailure,
                    );
                    state = AsyncValue.data(
                      await _syncUserProfile(isCompilingRegistration: true),
                    );
                    return Success.unit();
                  },
                );
              },
              (failure) {
                _log.error('Error getting auth identity', failure);
                throw failure;
              },
            );
          } catch (e) {
            // The password is already changed, so this step is done. The profile syncs again on the next start.
            _log.error('Profile sync failed after the password was set', e);
            if (_passwordStepDone()) return Success.unit();
            return Failure(AuthFailure.unknown());
          }
        },
        (failure) {
          _log.error(
            'Error confirming sign up for user: $phoneNumber',
            failure,
          );
          return Failure(failure);
        },
      );
    } finally {
      _isProcessingRegistration = false;
    }
  }

  bool _passwordStepDone() {
    final current = state.value;
    if (current is! SignedIn) return false;
    state = AsyncValue.data(current.copyWith(requiresPasswordSetup: false));
    return true;
  }

  void completeOnboarding() {
    state.whenData((currentState) {
      if (currentState is SignedIn) {
        state = AsyncValue.data(
          currentState.copyWith(isRegistrationComplete: true),
        );
      }
    });
  }

  Future<ResultDart<void, AuthFailure>> signOut() async {
    _log.info('Attempting to sign out user');
    // Later error reports on this phone must not be filed under the account that just left.
    Sentry.configureScope((scope) => scope.setUser(null));
    final previous = state;
    final authState = previous.value;
    ref.invalidate(sessionUnlockedProvider); // the next account starts locked
    state = const AsyncValue.loading();

    // Capture identity before clearing state so token cleanup is not skipped.
    final userId = authState?.currentUserAuthIdentity?.userId;

    if (userId != null) {
      _log.info('Clearing device token from backend during sign-out');
      try {
        // Best-effort cleanup with a timeout to prevent hanging the sign-out flow
        final result = await _userRepository
            .updateDeviceToken(userId, null)
            .timeout(const Duration(seconds: 3));

        result.fold(
          (_) => _log.info('Successfully cleared device token'),
          (failure) => _log.error('Failed to clear device token: $failure'),
        );
      } catch (e) {
        _log.error(
          'Error or timeout clearing device token during sign-out: $e',
        );
      }
    }

    late final ResultDart<void, AuthFailure> result;
    try {
      result = await _authRepository.signOut();
    } catch (_) {
      if (ref.mounted && state.isLoading) state = previous;
      rethrow;
    }
    result.fold(
      (success) {
        _log.info('Successfully signed out user');
        if (!kIsWeb) {
          _secureStorageService.clearPassport();
        }
        state = AsyncValue.data(AuthState.signedOut());
      },
      (failure) {
        _log.error('Error signing out user', failure);
        if (state.isLoading) state = previous;
      },
    );
    return result;
  }

  Future<ResultDart<ResetPasswordDomainResult, AuthFailure>> resetPassword(
    String identifier,
  ) => _authRepository.resetPassword(identifier);

  Future<ResultDart<ResetPasswordDomainResult, AuthFailure>>
  confirmResetPassword(ConfirmResetPasswordParams params) =>
      _authRepository.confirmResetPassword(params);

  Future<ResultDart<UpdatePasswordDomainResult, AuthFailure>> updatePassword(
    UpdatePasswordParams params,
  ) async {
    _log.info('Attempting to update password for user');
    final result = await _authRepository.updatePassword(params);
    await result.fold(
      (UpdatePasswordDomainResult success) {
        _log.info('Successfully updated password for user');
      },
      (failure) {
        _log.error('Error updating password for user', failure);
      },
    );
    return result;
  }

  Future<ResultDart<CodeDeliveryDetails, AuthFailure>>
  sendEmailVerificationCode() async {
    _log.info('Attempting to send email verification code');

    final result = await _authRepository.sendEmailVerificationCode();

    result.fold(
      (success) {
        _log.info(
          'Successfully sent email verification code to: ${success.destination}',
        );
      },
      (failure) {
        _log.error('Error sending email verification code', failure);
      },
    );

    return result;
  }

  Future<ResultDart<ConfirmUserAttributeDomainResult, AuthFailure>>
  confirmEmailVerificationCode(String confirmationCode) async {
    _log.info('Attempting to confirm email verification code');

    final result = await _authRepository.confirmEmailVerificationCode(
      confirmationCode,
    );

    return await result.fold(
      (success) async {
        _log.info(
          'Successfully confirmed email verification code. Triggering sync...',
        );

        state = AsyncData(await _syncUserProfile());
        ref.invalidate(userProfileProvider);
        return Success(success);
      },
      (failure) {
        _log.error('Error confirming email verification code', failure);
        return Failure(failure);
      },
    );
  }

  /// Reads the profile again from the sign-in service, after a contact change confirmed outside this class.
  Future<void> refreshProfile() async {
    state = AsyncData(await _syncUserProfile());
    ref.invalidate(userProfileProvider);
  }

  Future<ResultDart<UpdateUserAttributeDomainResult, AuthFailure>> updateEmail(
    String newEmail,
  ) async {
    _log.info('User is requesting an email update to: $newEmail');

    final result = await _authRepository.updateEmail(newEmail);

    return await result.fold(
      (success) async {
        // If Cognito says it's done (no verification needed), sync the DB now!
        if (success is UpdateUserAttributeSuccess) {
          // Or whatever your success check is
          _log.info('Email updated immediately. Syncing profile...');
          state = AsyncData(await _syncUserProfile());
          ref.invalidate(userProfileProvider);
        }
        _log.info('Email update result: $success');
        return Success(success);
      },
      (failure) {
        _log.error('Failed to initiate email update', failure);
        return Failure(failure);
      },
    );
  }
}
