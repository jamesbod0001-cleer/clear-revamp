import 'package:cleer/ui/storefront/widgets/setup_checklist.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

Storefront _shop({String? logo, String? city}) => Storefront.fromJson({
      'id': 's1', 'ownerId': 'u1', 'handle': 'ada', 'name': 'Ada Wigs', 'status': 'LIVE',
      if (logo != null) 'logo': {'key': logo},
      if (city != null) 'city': city,
    });

void main() {
  test('the steps left follow what the shop has', () {
    expect(setupStepsLeft(store: _shop(), listingCount: 0, shared: false), SetupStep.values);
    expect(setupStepsLeft(store: _shop(logo: 'storefronts/x/logo.jpg', city: 'Lekki, Lagos'), listingCount: 0, shared: false), [SetupStep.product, SetupStep.share]);
    expect(setupStepsLeft(store: _shop(logo: 'k', city: 'Lekki'), listingCount: 1, shared: true), isEmpty);
    expect(setupStepsLeft(store: _shop(logo: 'k', city: '  '), listingCount: 2, shared: true), [SetupStep.area]);
  });

  Future<List<SetupStep>> open(WidgetTester tester, Storefront store, {int listings = 0, bool shared = false}) async {
    final tapped = <SetupStep>[];
    await pumpScreen(tester, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: SetupChecklist(store: store, listingCount: listings, shared: shared, onStep: tapped.add))), size: const Size(430, 420));
    return tapped;
  }

  testWidgets('a finished shop shows no checklist', (tester) async {
    await open(tester, _shop(logo: 'k', city: 'Lekki'), listings: 1, shared: true);
    expect(find.byKey(const Key('setup-checklist')), findsNothing);
  });

  testWidgets('a shop with no picture shows "Add a shop picture" first, and each open row opens its page', (tester) async {
    final tapped = await open(tester, _shop(city: 'Lekki'), listings: 1);
    expect(find.text('2 of 4 done'), findsOneWidget);
    final rows = ['Add a shop picture', 'Add your area', 'Add your first product', 'Share with your contacts'].map((t) => tester.getTopLeft(find.text(t)).dy).toList();
    expect(rows, [...rows]..sort());
    await snap(tester, 'setup_checklist');
    await tester.tap(find.text('Add a shop picture'));
    await tester.tap(find.text('Add your area')); // done already: does nothing
    await tester.tap(find.text('Share with your contacts'));
    expect(tapped, [SetupStep.picture, SetupStep.share]);
  });
}
