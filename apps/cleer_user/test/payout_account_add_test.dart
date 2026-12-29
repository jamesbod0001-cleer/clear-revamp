import 'dart:async';

import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Me extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => const [];
}

const _account = PayoutDestination(accountNumber: '0123456789', bankCode: '044', bankName: 'Access Bank', accountName: 'OKAFOR ADA CHIOMA');

ProviderContainer _container(Future<Map<String, dynamic>> Function(PayoutDestination) server) {
  final c = ProviderContainer(overrides: [
    userProfileProvider.overrideWith(_Me.new),
    userPayoutDestinationsProvider.overrideWith(_Banks.new),
    payoutAccountAddProvider.overrideWithValue(server),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('adding a bank account goes through the server, which can hand back an account someone else saved first', () async {
    final sent = <PayoutDestination>[];
    final c = _container((a) async {
      sent.add(a);
      return {'accountNumber': a.accountNumber, 'bankCode': a.bankCode, 'bankName': a.bankName, 'accountName': 'OKAFOR ADA CHIOMA', 'createdAt': '2026-11-01T00:00:00.000Z'};
    });
    await c.read(userPayoutDestinationsProvider.future);
    c.listen(payoutDestinationViewModelProvider, (_, __) {}); // kept alive for the test, as an open sheet keeps it
    final command = c.read(payoutDestinationViewModelProvider.notifier).createPayoutDestinationCommand;
    await command.runAsync(_account);
    expect(sent.single.accountNumber, '0123456789');
    expect(command.value?.accountNumber, '0123456789');
    expect(c.read(userPayoutDestinationsProvider).value!.map((d) => d.accountNumber), ['0123456789'],
        reason: 'shown at once: an account taken back is an update the live list does not hear about');
  });

  test('a refusal shows the server’s own sentence', () async {
    final c = _container((a) async => throw BackendException.fromServer(
        'BANK_ACCOUNT_BUSY|Another Cleer account still has money being paid into this bank account. Try again once that is done, or contact support.'));
    await c.read(userPayoutDestinationsProvider.future);
    c.listen(payoutDestinationViewModelProvider, (_, __) {}); // kept alive for the test, as an open sheet keeps it
    final command = c.read(payoutDestinationViewModelProvider.notifier).createPayoutDestinationCommand;
    final errors = <Object>[];
    command.errors.addListener(() {
      final e = command.errors.value;
      if (e != null) errors.add(e.error);
    });
    command.run(_account);
    for (var i = 0; i < 100 && errors.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(errors.single, isA<UnknownDataFailure>()
        .having((f) => f.code, 'code', 'BANK_ACCOUNT_BUSY')
        .having((f) => f.message, 'message', startsWith('Another Cleer account still has money')));
    expect(c.read(userPayoutDestinationsProvider).value, isEmpty);
  });
}
