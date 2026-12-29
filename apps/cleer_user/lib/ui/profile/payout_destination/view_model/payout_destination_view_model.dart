import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_api/src/services/api/client_write.dart' show sendClientWriteForResult;
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:command_it/command_it.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show Provider, FutureProvider;


part 'payout_destination_view_model.g.dart';

/// Asks the server whether an account may be paid into: it looks up the bank's own name and applies the payout name
/// rule. Returns `{ok, bankName (only when ok), expected}`. A provider so tests can answer without a server.
final payoutAccountCheckProvider = Provider<Future<Map<String, dynamic>> Function(String accountNumber, String bankCode)>(
  (ref) => (accountNumber, bankCode) => sendClientWriteForResult(Amplify.API, 'checkPayoutAccount', {'accountNumber': accountNumber, 'bankCode': bankCode}),
);

/// Saves a payout account through the server, which checks the bank's own name against the caller's verified name. An
/// account someone else saved first comes to the caller when the bank says it is theirs and not the other person's.
/// Returns the saved account.
final payoutAccountAddProvider = Provider<Future<Map<String, dynamic>> Function(PayoutDestination account)>(
  (ref) => (account) => sendClientWriteForResult(Amplify.API, 'addPayoutAccount', {
    'accountNumber': account.accountNumber, 'bankCode': account.bankCode, 'bankName': account.bankName,
  }),
);

/// Removes a saved payout account through the server, which refuses while a deal not yet paid out still pays to it.
/// With [moveTo], those deals are first moved to that account, which needs the PIN or password ([secret]) as a
/// release does. Returns `{removed, openDeals, amount}`.
final payoutAccountRemoveProvider = Provider<Future<Map<String, dynamic>> Function(PayoutDestination account, PayoutDestination? moveTo, String? secret)>(
  (ref) => (account, moveTo, secret) => sendClientWriteForResult(Amplify.API, 'removePayoutAccount', {
    'accountNumber': account.accountNumber, 'bankCode': account.bankCode,
    if (moveTo != null) ...{'moveToAccountNumber': moveTo.accountNumber, 'moveToBankCode': moveTo.bankCode},
    // The server checks the PIN when one is set, otherwise the password: the one box carries either.
    if (secret != null) ...{'pin': secret, 'password': secret},
  }),
);

/// Asks the server which saved account is the main one, and tells it a new choice. Providers so tests can answer
/// without a server.
final mainPayoutReadProvider = Provider<Future<Map<String, dynamic>> Function()>(
  (ref) => () => sendClientWriteForResult(Amplify.API, 'mainPayoutAccount', const {}),
);
final mainPayoutSetProvider = Provider<Future<Map<String, dynamic>> Function(PayoutDestination account)>(
  (ref) => (account) => sendClientWriteForResult(Amplify.API, 'setMainPayoutAccount', {'accountNumber': account.accountNumber, 'bankCode': account.bankCode}),
);

/// The saved account that sales from the seller's links, shop and pay code are paid into. Each ordinary deal asks
/// for its own bank, so this matters only for those standing offers. Null when the server can't say.
final mainPayoutAccountProvider = FutureProvider.autoDispose<({String accountNumber, String bankCode})?>((ref) async {
  // Adding or removing a bank can change which one is main.
  ref.watch(userPayoutDestinationsProvider);
  try {
    final r = await ref.watch(mainPayoutReadProvider)();
    final number = r['accountNumber'], code = r['bankCode'];
    return number is String && code is String ? (accountNumber: number, bankCode: code) : null;
  } catch (_) {
    return null;
  }
});

/// The account still pays out on deals that aren't finished, so it was kept.
class PayoutAccountInUse implements Exception {
  const PayoutAccountInUse(this.openDeals, this.amount);
  final int openDeals;
  final double amount;
}

/// What "Remove account" sends: the account, and optionally where to move its open deals first, with the PIN or
/// password that moving them needs.
typedef RemovePayoutAccountParams = ({PayoutDestination account, PayoutDestination? moveTo, String? secret});

@riverpod
class PayoutDestinationViewModel extends _$PayoutDestinationViewModel {
  final _log = AmplifyLogger(tr.payoutdestinationviewmodel);

  // 1. ADD THESE TO TRACK LIVE INPUT
  String? _targetBankCode;
  String? _targetAccountNumber;

  void updateResolutionTargets(String? bankCode, String? accountNumber) {
    _targetBankCode = bankCode;
    _targetAccountNumber = accountNumber;
  }

  @override
  void build() {
    resolveAccountForPayoutDestinationCommand =
        Command.createAsync<ResolveAccountParams, String>(
          _resolveAccountForPayoutDestination,
          errorFilter: const LocalErrorFilter(),
          initialValue: '',
        );
    createPayoutDestinationCommand =
        Command.createAsync<PayoutDestination, PayoutDestination?>(
          _createPayoutDestination,
          errorFilter: const LocalErrorFilter(),
          initialValue: null,
        );
    deletePayoutDestinationCommand =
        Command.createAsync<RemovePayoutAccountParams, PayoutDestination?>(
          _deletePayoutDestination,
          errorFilter: const LocalErrorFilter(),
          initialValue: null,
        );
  }

  late Command<ResolveAccountParams, String>
  resolveAccountForPayoutDestinationCommand;
  late Command<PayoutDestination, PayoutDestination?>
  createPayoutDestinationCommand;
  late Command<RemovePayoutAccountParams, PayoutDestination?>
  deletePayoutDestinationCommand;

  Future<String> _resolveAccountForPayoutDestination(
    ResolveAccountParams params,
  ) async {
    final user = ref.read(userProfileProvider).value;
    if (user == null) throw DataFailure.notFound();

    // 2. THE SELF-HEALING LOOP
    while (true) {
      final bankCode = _targetBankCode;
      final accountNumber = _targetAccountNumber;

      // Safety exit if they deleted the input
      if (bankCode == null ||
          accountNumber == null ||
          accountNumber.length != 10) {
        return '';
      }

      // Wait 500ms before hitting Flutterwave
      await Future.delayed(const Duration(milliseconds: 500));

      // Did the user type a new number while we waited?
      if (_targetBankCode != bankCode ||
          _targetAccountNumber != accountNumber) {
        _log.info('Input changed during debounce. Looping.');
        continue;
      }

      // The server looks up the bank's own name and checks it with the same rule payouts use (legal or business
      // name), so an account that would be held at payout is refused here instead.
      final Map<String, dynamic> check;
      try {
        check = await ref.read(payoutAccountCheckProvider)(accountNumber, bankCode);
      } catch (e) {
        if (_targetBankCode != bankCode || _targetAccountNumber != accountNumber) continue;
        _log.error('Error checking account: $e');
        rethrow;
      }

      // Did the user type a new number while the API was loading?
      if (_targetBankCode != bankCode ||
          _targetAccountNumber != accountNumber) {
        _log.info('Input changed during API call. Silently looping.');
        continue;
      }

      if (check['ok'] != true) {
        // Never show the holder's name: it may be a stranger's account.
        throw DataFailure.unknown(message: tr.theResolvedAccountNameDoesNot);
      }
      return '${check['bankName'] ?? ''}';
    }
  }


  // Future<String> _resolveAccountForPayoutDestination(
  //   ResolveAccountParams params,
  // ) async {
  //   final user = ref.read(userProfileProvider).value;
  //   if (user == null) throw DataFailure.notFound();
  //   final result = await ref
  //       .read(flutterwaveUseCaseProvider.notifier)
  //       .resolveAccount(params);
  //   return result.fold(
  //     (resolveAccountName) {
  //       final fullName = "${user.firstName} ${user.lastName}";
  //
  //       final isMatch = IdentityUtils.isNameMatch(
  //         userName: fullName,
  //         bankAccountName: resolveAccountName,
  //       );
  //
  //       if (!isMatch) {
  //         _log.warn(
  //           "Name Mismatch: App ($fullName) vs Bank ($resolveAccountName)",
  //         );
  //         // Throw a custom failure that Cleer can catch and show in the UI
  //         throw DataFailure.unknown(
  //           message:
  //               "The resolved account name '$resolveAccountName' does not match your profile name. Please use an account in your name.",
  //         );
  //       }
  //
  //       _log.info("Account verified: $resolveAccountName");
  //       return resolveAccountName;
  //     },
  //     (failure) {
  //       _log.error("Error resolving account: $failure");
  //       throw failure;
  //     },
  //   );
  // }

  Future<PayoutDestination?> _createPayoutDestination(
    PayoutDestination payoutDestination,
  ) async {
    final user = ref.read(userProfileProvider).value;
    if (user == null) throw DataFailure.notFound();
    _log.info("Creating payout destination");
    final Map<String, dynamic> saved;
    try {
      saved = await ref.read(payoutAccountAddProvider)(payoutDestination);
    } catch (e) {
      _log.error("Error creating payout destination: $e");
      // The server's own sentence (for one, an account already on another Cleer account) is what the sheet shows.
      String? code, message;
      try { code = (e as dynamic).code as String?; message = (e as dynamic).message as String?; } catch (_) {}
      throw DataFailure.unknown(code: code, message: message ?? '$e');
    }
    final created = PayoutDestination(
      accountNumber: '${saved['accountNumber'] ?? payoutDestination.accountNumber}',
      bankCode: '${saved['bankCode'] ?? payoutDestination.bankCode}',
      bankName: '${saved['bankName'] ?? payoutDestination.bankName}',
      accountName: '${saved['accountName'] ?? payoutDestination.accountName}',
      createdAt: DateTime.tryParse('${saved['createdAt']}'),
      user: user,
    );
    _log.info("Payout destination created: $created");
    // Saved on the server; show it now rather than wait for the live update (an account taken back from someone
    // else is an update, which the live list does not hear about).
    ref.read(userPayoutDestinationsProvider.notifier).addLocal(created);
    return created;
  }

  Future<PayoutDestination?> _deletePayoutDestination(
    RemovePayoutAccountParams params,
  ) async {
    _log.info("Removing payout destination");
    final out = await ref.read(payoutAccountRemoveProvider)(params.account, params.moveTo, params.secret);
    if (out['removed'] != true) {
      throw PayoutAccountInUse((out['openDeals'] as num?)?.toInt() ?? 0, (out['amount'] as num?)?.toDouble() ?? 0);
    }
    // The server deleted it; drop it from the list now rather than wait for the live update.
    ref.read(userPayoutDestinationsProvider.notifier).removeLocal(params.account);
    return params.account;
  }
}
