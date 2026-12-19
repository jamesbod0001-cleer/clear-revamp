import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Couriers implements DeliveryRepository {
  _Couriers(this.quotes, {this.lastAddress});
  /// What the server holds as this buyer's last delivery address.
  final Map<String, dynamic>? lastAddress;
  final List<Map<String, dynamic>> quotes;
  final calls = <(String, String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((agreementId, action, payload));
    if (action == 'myDropoff') return Success({'dropoff': lastAddress});
    return Success({'quotes': quotes});
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

const _listing = StoreListing(id: 'l1', title: 'Shoes', price: 10000, category: 'physical_goods', deliveryMethods: ['COURIER', 'MEETUP'], weightKg: 1.5);
String _total(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data!;

Future<BuyDeliveryChoice?> Function() _open(WidgetTester tester, _Couriers repo) {
  BuyDeliveryChoice? result;
  var done = false;
  return () async {
    if (!done) {
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<BuyDeliveryChoice>(
                builder: (_) => const Padding(padding: EdgeInsets.all(16), child: BuyDeliverySheet(listing: _listing, quantity: 2, itemTotal: 20000, buyerName: 'Ada Buyer', buyerPhone: '08098765432')),
              ),
              onDidRemovePage: (_) {},
            ),
          ),
        ),
        overrides: [deliveryRepositoryProvider.overrideWithValue(repo)],
        size: const Size(390, 1400),
      );
      done = true;
    }
    return result;
  };
}

Future<void> _fillAddress(WidgetTester tester) async {
  await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '5 Bode Thomas Street, Surulere');
  await tester.enterText(find.widgetWithText(TextField, 'Nearest landmark or bus stop'), 'National Stadium');
  await tester.tap(find.byKey(const ValueKey('delivery-state')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lagos').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the address used last time is offered with one tap, so it is not typed again', (tester) async {
    final repo = _Couriers([
      {'provider': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24, 'quoteToken': 'tok-fez'},
    ], lastAddress: {'name': 'Ada Buyer', 'address': '5 Bode Thomas Street, Surulere, near National Stadium, Lagos', 'state': 'Lagos', 'phone': '+2348098765432'});
    await _open(tester, repo)();
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'See delivery prices')).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('useLastAddress')));
    await tester.pumpAndSettle();
    // One tap is enough: the prices are asked for without pressing "See delivery prices".
    final (_, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect(action, 'prequote');
    expect((payload['dropoff'] as Map)['state'], 'Lagos');
    // The saved line goes back into its own boxes, and is sent again exactly as it was saved.
    expect((payload['dropoff'] as Map)['address'], '5 Bode Thomas Street, Surulere, near National Stadium, Lagos');
    expect(find.widgetWithText(TextField, '5 Bode Thomas Street, Surulere'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'near National Stadium'), findsOneWidget);
    expect(find.text('Fez Delivery'), findsWidgets);
  });

  test('the state named in the last search area starts the State box', () {
    expect(stateInArea({'label': 'Ikeja, Lagos', 'area': 'Ikeja'}), 'Lagos');
    expect(stateInArea({'typed': 'wuse abuja'}), 'FCT Abuja');
    expect(stateInArea({'typed': 'Ikeja'}), isNull);
    expect(stateInArea(null), isNull);
  });

  testWidgets('the buyer sees courier prices and the whole payment before any deal is made', (tester) async {
    final repo = _Couriers([
      {'provider': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24, 'quoteToken': 'tok-fez'},
      {'provider': 'Kwik', 'serviceName': 'Same day', 'price': 4000, 'etaHours': 6, 'quoteToken': 'tok-kwik'},
    ]);
    await _open(tester, repo)();
    // Before an address there is no price, and the total is the item and its payment fee only.
    expect(_total(tester), '₦20,650');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'See delivery prices')).onPressed, isNull);

    await _fillAddress(tester);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    final (id, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect([id, action, payload['listingId'], payload['quantity']], ['-', 'prequote', 'l1', 2]);
    expect(payload['dropoff'], {'name': 'Ada Buyer', 'address': '5 Bode Thomas Street, Surulere, near National Stadium, Lagos', 'state': 'Lagos', 'phone': '08098765432'});

    // Cheapest is chosen first: item 20,000 + delivery 2,500, and the Cleer fee (2.5% + ₦150) on both.
    expect(find.text('Fez Delivery'), findsOneWidget);
    expect(find.text('Delivery'), findsOneWidget);
    expect(_total(tester), '₦23,212.50');
    await snap(tester, 'buy-delivery-prices');
    await tester.tap(find.text('Kwik'));
    await tester.pumpAndSettle();
    expect(_total(tester), '₦24,750');

    // Changing the address throws the prices away: a price belongs to one address.
    await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '9 Awolowo Road, Ikoyi');
    await tester.pumpAndSettle();
    expect(find.text('Kwik'), findsNothing);
    expect(_total(tester), '₦20,650');
  });

  testWidgets('arranging with the seller adds no delivery money, and no courier on the route says so', (tester) async {
    final repo = _Couriers(const []);
    await _open(tester, repo)();
    await _fillAddress(tester);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No courier delivers on this route'), findsOneWidget);
    await tester.tap(find.text('Arrange with the seller'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Any delivery cost is paid outside this payment'), findsWidgets);
    expect(_total(tester), '₦20,650');
    expect(find.text('Continue to Payment'), findsOneWidget);
  });
}
