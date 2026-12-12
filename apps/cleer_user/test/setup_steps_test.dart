import 'dart:async';

import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/routing/safe_path.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _first = PayoutDestination(accountNumber: '0123456789', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 1, 1));
final _second = PayoutDestination(accountNumber: '2222222222', bankCode: '057', bankName: 'Zenith Bank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 6, 1));

class _NoBanks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => [];
}

void main() {
  test('every row of "Finish setting up" opens from the welcome page, before "Go to home" is pressed', () {
    // The same pages the checklist pushes (setup_checklist_card.dart). If a route moves, this says so.
    expect(isSetupStepPath(PayoutDestinationRoute().location), isTrue);
    expect(isSetupStepPath(ManageNotificationsRoute().location), isTrue);
    expect(isSetupStepPath(AddEmailRoute().location), isTrue);
    expect(isSetupStepPath(VerifyEmailRoute().location), isTrue);
  });

  test('nothing else opens before the account setup is finished', () {
    expect(isSetupStepPath('/home'), isFalse);
    expect(isSetupStepPath('/profile'), isFalse);
    expect(isSetupStepPath('/agreements'), isFalse);
    expect(isSetupStepPath('/profile/payout_destination/extra'), isFalse);
  });

  test('a bank just added shows at once, and the live update for the same account does not show it twice', () async {
    final box = ProviderContainer(overrides: [userPayoutDestinationsProvider.overrideWith(_NoBanks.new)]);
    addTearDown(box.dispose);
    await box.read(userPayoutDestinationsProvider.future);
    final banks = box.read(userPayoutDestinationsProvider.notifier);

    banks.addLocal(_first);
    expect(box.read(userPayoutDestinationsProvider).value, [_first]);
    banks.addLocal(_first);
    expect(box.read(userPayoutDestinationsProvider).value, hasLength(1));
    banks.addLocal(_second);
    expect(box.read(userPayoutDestinationsProvider).value, hasLength(2));
  });

  test('the same account number at a different bank is a different account', () {
    final other = PayoutDestination(accountNumber: '0123456789', bankCode: '057', bankName: 'Zenith Bank', accountName: 'Ada Okafor');
    expect(withPayoutDestination([_first], other), hasLength(2));
    expect(withPayoutDestination([_first], _first), hasLength(1));
  });
}
