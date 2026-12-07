import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'package:cleer/ui/home/activity_timeline/widgets/activity_details_screen.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

// A shop staff member's taps, end to end: the owner manages the team, products staff remove an item and leave,
// shipping staff open an order (and see which one it is), and the delivery forms never send staff to a page they
// can't open or offer a payment that is the owner's.

/// Answers storefront actions like the server and records what was asked.
class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.answers);
  final Map<String, Map<String, dynamic>> answers;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success(answers[action] ?? const {'ok': true});
  }
}

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

class _NoRiders implements DeliveryRepository {
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async => Success({'riders': [], 'saved': false});
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
}

Future<void> _confirmDialog(WidgetTester tester, String yes) async {
  await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(yes)));
  await settle(tester);
}

void main() {
  testWidgets('the owner moves a staff member to Shipping, and is asked before removing them', (tester) async {
    final shop = _Shop({
      'staffList': {'staff': [{'id': 'st1', 'name': 'Kemi A', 'role': 'LISTINGS', 'status': 'ACTIVE'}]},
    });
    await pumpScreen(tester, const RealStaffScreen(), overrides: [storefrontRepositoryProvider.overrideWithValue(shop)]);
    await settle(tester);
    await snap(tester, 'staff-owner-team');
    await tester.tap(find.text('Move to Shipping'));
    await settle(tester);
    expect(shop.calls.where((c) => c.$1 == 'staffSetRole').single.$2, {'id': 'st1', 'role': 'SHIPPING'});
    await tester.tap(find.byKey(const ValueKey('staffRemove:st1')));
    await settle(tester);
    expect(find.text('Remove Kemi A from your team?'), findsOneWidget);
    expect(shop.calls.any((c) => c.$1 == 'staffRemove'), isFalse, reason: 'nothing happens until the owner confirms');
    await _confirmDialog(tester, 'Remove');
    expect(shop.calls.where((c) => c.$1 == 'staffRemove').single.$2, {'id': 'st1'});
  });

  testWidgets('products staff remove an item for the shop and can leave the team', (tester) async {
    final shop = _Shop({
      'staffShop': {
        'store': {'id': 'shop', 'name': 'Tunde Gadgets'},
        'listings': [{'id': 'l1', 'storefrontId': 'shop', 'ownerId': 'owner', 'title': 'Phone case', 'price': 5000, 'category': 'physical_goods', 'active': true, 'stock': 3}],
      },
      'myListingQuestions': {'questions': []},
    });
    const me = (id: 'st1', storefrontId: 'shop', shopName: 'Tunde Gadgets', role: 'LISTINGS', status: 'ACTIVE');
    await pumpScreen(tester, const StaffShopScreen(shop: me), size: const Size(390, 1000), overrides: [storefrontRepositoryProvider.overrideWithValue(shop)]);
    await settle(tester);
    await snap(tester, 'staff-products');
    await tester.tap(find.byKey(const ValueKey('staffRemoveListing:l1')));
    await settle(tester);
    await _confirmDialog(tester, 'Remove');
    expect(shop.calls.where((c) => c.$1 == 'deleteListing').single.$2, {'id': 'l1', 'asStoreId': 'shop'});
    await tester.tap(find.byKey(const ValueKey('staffLeave')));
    await settle(tester);
    expect(find.text('Leave Tunde Gadgets’s team?'), findsOneWidget);
    await _confirmDialog(tester, 'Leave');
    expect(shop.calls.where((c) => c.$1 == 'staffLeave').single.$2, {'id': 'st1'});
  });

  testWidgets('shipping staff open an order and the delivery page says which order it is', (tester) async {
    final shop = _Shop({
      'staffOrders': {'orders': [{'id': 'o1', 'code': 'AAAA-BBBB', 'item': 'iPhone 13', 'buyer': 'Tolu', 'status': 'FUNDED', 'shipped': false}]},
    });
    const me = (id: 'st2', storefrontId: 'shop', shopName: 'Tunde Gadgets', role: 'SHIPPING', status: 'ACTIVE');
    await pumpScreen(tester, const StaffShopScreen(shop: me), size: const Size(390, 1400), overrides: [
      ...guestOverrides,
      storefrontRepositoryProvider.overrideWithValue(shop),
      deliveryRepositoryProvider.overrideWithValue(_NoRiders()),
      agreementDeliveryProvider('o1').overrideWith(() => _Delivery(const DeliveryState(actions: {}))),
    ]);
    await settle(tester);
    await tester.tap(find.text('iPhone 13'));
    await settle(tester);
    expect(find.byType(DeliveryScreen), findsOneWidget);
    expect(find.text('#AAAA-BBBB · iPhone 13'), findsOneWidget, reason: 'staff can’t read the deal, so the order line comes from their list');
    expect(find.textContaining('Tolu'), findsWidgets);
    await snap(tester, 'staff-ship-order');
  });

  testWidgets('a meetup order: staff are pointed to the owner instead of a chat they can’t open', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'o1', amount: 0, asStaff: true, buyerName: 'Tolu'))), size: const Size(390, 1400), overrides: [
      ...guestOverrides,
      deliveryRepositoryProvider.overrideWithValue(_NoRiders()),
      agreementDeliveryProvider('o1').overrideWith(() => _Delivery(const DeliveryState(paidDeliveryFee: 0))),
    ]);
    await settle(tester);
    // The buyer paid nothing for a courier: staff are told before they fill the form.
    expect(find.byKey(const ValueKey('staffUnpaidCourier')), findsOneWidget);
    await tester.tap(find.text('In person'));
    await settle(tester);
    expect(find.text('Message Tolu'), findsNothing);
    expect(find.byKey(const ValueKey('staffMeetupNote')), findsOneWidget);
    await snap(tester, 'staff-meetup');
  });

  testWidgets('a rider sent by staff starts at the shop’s pickup and is paid directly', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'o1', amount: 0, asStaff: true))), size: const Size(390, 2600), overrides: [
      ...guestOverrides,
      deliveryRepositoryProvider.overrideWithValue(_NoRiders()),
      agreementDeliveryProvider('o1').overrideWith(() => _Delivery(const DeliveryState(shopPickup: '12 Allen Avenue, Ikeja'))),
    ]);
    await settle(tester);
    await tester.tap(find.text('My rider'));
    await settle(tester);
    final pickup = tester.widget<TextField>(find.byKey(const ValueKey('rider-pickup')));
    expect(pickup.controller!.text, '12 Allen Avenue, Ikeja');
    expect(find.text('Pay the rider directly. Only the shop owner can pay a rider through Cleer.'), findsOneWidget);
    expect(find.descendant(of: find.byType(AssignRiderSheet), matching: find.byType(Switch)), findsNothing);
    await snap(tester, 'staff-rider');
  });

  testWidgets('an owner’s courier payment and rider fee show where they stand, with no pay button for staff', (tester) async {
    const waiting = RiderPayment(id: 'p1', amount: 1200, status: 'AWAITING_FUNDING');
    await pumpScreen(tester, const Scaffold(body: Column(children: [SellerPaymentCard(payment: waiting, asStaff: true), SellerPaymentCard(payment: waiting)])));
    await settle(tester);
    expect(find.text('The shop owner’s courier payment of ₦1,200 hasn’t arrived yet. They pay it from their Cleer app.'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget, reason: 'only the owner’s own card has the pay button');
  });

  testWidgets('the team invite in activity opens Business tools', (tester) async {
    await pumpScreen(tester, const ActivityDetailsScreen(id: 'invite'), overrides: [
      activityDetailsProvider('invite').overrideWith((ref) async => {
            'activity': {'heading': 'Shop team invite', 'supportingText': 'Tunde Gadgets invited you to help with shipping. Open Business tools to accept.'},
            'agreementId': null,
            'businessTools': true,
          }),
    ], extraRoutes: [
      GoRoute(path: const BusinessToolsRoute().location, builder: (_, _) => const Scaffold(body: Text('Business tools hub'))),
    ]);
    await settle(tester);
    await tester.tap(find.text('Open Business tools'));
    await tester.pumpAndSettle();
    expect(find.text('Business tools hub'), findsOneWidget);
  });
}
