import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart'
    show DataFailure, StorefrontRepository, User;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:result_dart/result_dart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

/// A signed-in buyer: the shop's buttons work straight away.
class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

/// The buyer's own account: buying starts by looking for a checkout this person left unfinished.
class _Buyer extends UserProfile {
  @override
  FutureOr<User?> build() => const User(id: 'u1', identityId: 'i1', phoneNumber: '+2348035551234', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: 'c1');
}

/// A shop with no unfinished checkout for this buyer.
class _Checkout extends Fake implements StorefrontRepository {
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async => const Success({});
}

class _RestockRepository extends Fake implements StorefrontRepository {
  final actions = <String>[];
  bool watching = false;

  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    actions.add(action);
    expect(payload['listingId'], 'item');
    if (action == 'startRestockWatch') watching = true;
    if (action == 'stopRestockWatch') watching = false;
    return Success({'watching': watching});
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'a sold-out listing lets a buyer start and stop a restock alert',
    (tester) async {
      final watch = _RestockRepository();
      await pumpScreen(
        tester,
        const PublicStorefrontScreen(handle: 'ada-shop'),
        overrides: [
          guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
          storefrontRepositoryProvider.overrideWithValue(watch),
          publicStorefrontProvider('ada-shop').overrideWith(
            (ref) async => const Storefront(
              id: 'shop',
              ownerId: 'ada',
              handle: 'ada-shop',
              name: 'Ada Shop',
              status: 'LIVE',
              listings: [
                StoreListing(
                  id: 'item',
                  title: 'Ankara fabric',
                  price: 2500,
                  category: 'physical_goods',
                  stock: 0,
                ),
              ],
            ),
          ),
        ],
      );
      // Trust-Public: the page says its figures were just read from Cleer.
      expect(find.text('Checked just now'), findsOneWidget);
      await tester.tap(find.text('Tell me when it’s back'));
      await tester.pumpAndSettle();
      expect(watch.watching, isTrue);
      await tester.tap(find.text('Stop restock alert'));
      await tester.pumpAndSettle();
      expect(watch.watching, isFalse);
      expect(watch.actions, [
        'restockWatchStatus',
        'startRestockWatch',
        'stopRestockWatch',
      ]);
    },
  );

  testWidgets('buyers can choose a quantity up to the available stock', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const PublicStorefrontScreen(handle: 'ada-shop'),
      overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
        userProfileProvider.overrideWith(_Buyer.new),
        storefrontRepositoryProvider.overrideWithValue(_Checkout()),
        publicStorefrontProvider('ada-shop').overrideWith(
          (ref) async => const Storefront(
            id: 'shop',
            ownerId: 'ada',
            handle: 'ada-shop',
            name: 'Ada Shop',
            status: 'LIVE',
            listings: [
              StoreListing(
                id: 'item',
                title: 'Ankara fabric',
                price: 2500,
                category: 'physical_goods',
                stock: 2,
              ),
            ],
          ),
        ),
      ],
    );

    await tester.tap(find.text('Buy safely with Cleer'));
    await tester.pumpAndSettle();
    expect(find.text('How many do you want?'), findsOneWidget);

    final addOne = find.widgetWithIcon(IconButton, Icons.add);
    await tester.tap(addOne);
    await tester.pumpAndSettle();
    // Two items: the price, the Cleer fee (2.5% + ₦150) and the total are all shown before the buyer continues.
    expect(find.text('₦5,000'), findsOneWidget);
    expect(find.text('Cleer fee'), findsOneWidget);
    expect(find.text('₦275'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data, '₦5,275');
    expect(tester.widget<IconButton>(addOne).onPressed, isNull);
  });

  test('a shop code price is rounded the way the deal is made', () {
    expect(promoUnitPrice(2500, 10), 2250);
    expect(promoUnitPrice(333, 15), 283.05);
    expect(promoUnitPrice(150, 50), 100, reason: 'never below the ₦100 minimum');
  });

  testWidgets('with a shop code the buyer sees the discounted price on the card and before paying', (tester) async {
    await pumpScreen(
      tester,
      const PublicStorefrontScreen(handle: 'ada-shop'),
      size: const Size(390, 1400),
      overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
        userProfileProvider.overrideWith(_Buyer.new),
        storefrontRepositoryProvider.overrideWithValue(_Checkout()),
        shopPromoProvider('ada-shop').overrideWith((ref) => (code: 'SAVE10', percent: 10)),
        publicStorefrontProvider('ada-shop').overrideWith(
          (ref) async => const Storefront(
            id: 'shop',
            ownerId: 'ada',
            handle: 'ada-shop',
            name: 'Ada Shop',
            status: 'LIVE',
            listings: [StoreListing(id: 'item', title: 'Ankara fabric', price: 2500, category: 'physical_goods', stock: 2)],
          ),
        ),
      ],
    );
    expect(find.text('₦2,250.00'), findsOneWidget);
    await tester.tap(find.text('Buy safely with Cleer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('₦4,500'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data, '₦4,762.50');
  });

  testWidgets('appointment time is shown before a buyer can continue', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const PublicStorefrontScreen(handle: 'ada-shop'),
      overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
        userProfileProvider.overrideWith(_Buyer.new),
        storefrontRepositoryProvider.overrideWithValue(_Checkout()),
        publicStorefrontProvider('ada-shop').overrideWith(
          (ref) async => Storefront(
            id: 'shop',
            ownerId: 'ada',
            handle: 'ada-shop',
            name: 'Ada Shop',
            status: 'LIVE',
            listings: [
              StoreListing(
                id: 'appointment',
                title: 'Hair appointment',
                price: 7500,
                category: 'service_work',
                stock: 1,
                bookingStartsAt: DateTime.utc(
                  DateTime.now().year + 1,
                  1,
                  15,
                  13,
                ).toIso8601String(),
              ),
            ],
          ),
        ),
      ],
    );
    expect(find.textContaining('2:00 PM Nigeria time'), findsOneWidget);
    await tester.tap(find.text('Book this time'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Check the time before paying'), findsOneWidget);
    expect(find.widgetWithIcon(IconButton, Icons.add), findsNothing);
  });

  for (final off in [false, true]) {
    testWidgets('Biz-Bookings: the booking shows the shop’s no-show terms (${off ? 'off' : 'on'})', (tester) async {
      await pumpScreen(tester, const PublicStorefrontScreen(handle: 'ada-shop'), overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
        userProfileProvider.overrideWith(_Buyer.new),
        storefrontRepositoryProvider.overrideWithValue(_Checkout()),
        publicStorefrontProvider('ada-shop').overrideWith((ref) async => Storefront(
              id: 'shop', ownerId: 'ada', handle: 'ada-shop', name: 'Ada Shop', status: 'LIVE', bookingNoShowOff: off,
              listings: [
                StoreListing(id: 'appointment', title: 'Hair appointment', price: 7500, category: 'service_work', stock: 1,
                    bookingStartsAt: DateTime.utc(DateTime.now().year + 1, 1, 15, 13).toIso8601String()),
              ],
            )),
      ]);
      await tester.tap(find.text('Book this time'));
      await tester.pumpAndSettle();
      final terms = tr.businessBookingNoShowTermsWait(CleerRules.bookingNoShowPercent, CleerRules.bookingNoShowWait.inMinutes);
      expect(find.text(terms), off ? findsNothing : findsOneWidget);
      expect(find.text(tr.businessBookingLateCancelTerms), off ? findsNothing : findsOneWidget);
      expect(find.text(tr.businessBookingNoShowFree), off ? findsOneWidget : findsNothing);
    });
  }
}
