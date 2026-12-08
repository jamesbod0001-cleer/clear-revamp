import 'package:cleer/domain/providers/v5/v5_providers.dart' show runPublic;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, kycRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Moves the caller's older account onto the number they have now (account-action `recoverAccount`). The server
/// allows it only for someone it has just shown, by a selfie that matched the ID, to be that account's owner, and
/// answers with the number masked. Throws with the server's sentence when it cannot be done here.
final accountRecoveryProvider = Provider<Future<Map<String, dynamic>> Function()>(
  (ref) => () async => (await ref.read(kycRepositoryProvider).accountAction('recoverAccount')).getOrThrow(),
);

/// Confirms a sign-up on a number that is already another account's sign-in (public-lookup `freshStartConfirm`).
/// The server checks the code texted to the number and moves the sign-in to the new account; the other account
/// keeps everything else. Takes the hidden sign-up name, never the phone number.
final freshStartConfirmProvider = Provider<Future<void> Function(String username, String code)>(
  (ref) => (username, code) async {
    await runPublic(ref.read(growthRepositoryProvider), 'freshStartConfirm', {'username': username, 'code': code});
  },
);
