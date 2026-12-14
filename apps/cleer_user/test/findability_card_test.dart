import 'package:cleer/ui/storefront/widgets/area_field.dart';
import 'package:cleer/ui/storefront/widgets/findability_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test('the server’s codes are read in order; unknown ones are left out', () {
    expect(findIssuesOf({'findable': false, 'issues': ['NO_AREA', 'SOMETHING_NEW', 'NO_PRODUCT']}), [FindIssue.noArea, FindIssue.noProduct]);
    expect(findIssuesOf({'findable': true, 'issues': []}), isEmpty);
    expect(findIssuesOf('nonsense'), isEmpty);
  });

  test('a known area gives its map point; anything else gives none', () {
    expect(pointOfArea('Ikeja, Lagos'), (latitude: 6.6018, longitude: 3.3515));
    expect(pointOfArea('ikeja'), (latitude: 6.6018, longitude: 3.3515));
    expect(pointOfArea('Alaba Market'), isNull);
  });

  testWidgets('a shop that can be found says so in one line', (tester) async {
    await pumpScreen(tester, Scaffold(body: FindabilityCard(issues: const [], onFix: (_) {})));
    expect(find.byKey(const Key('findable-yes')), findsOneWidget);
    expect(find.text('Buyers near you can find your shop in Find a product.'), findsOneWidget);
  });

  testWidgets('each thing hiding the shop is named with a button that fixes it', (tester) async {
    final fixed = <FindIssue>[];
    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: FindabilityCard(issues: FindIssue.values, onFix: fixed.add))), size: const Size(420, 1200));
    expect(find.text('Buyers can\'t find your shop yet'), findsOneWidget);
    for (final text in ['Your shop is paused.', 'Your ID is not verified.', 'You have no payout bank account.', 'Your shop has no city or area.', 'No product is in stock and showing.']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byKey(const Key('findable-fix-lostDispute')), findsNothing, reason: 'nothing the seller can tap to fix a lost dispute');
    await tester.tap(find.byKey(const Key('findable-fix-noArea')));
    await tester.tap(find.byKey(const Key('findable-fix-noProduct')));
    expect(fixed, [FindIssue.noArea, FindIssue.noProduct]);
    await snap(tester, 'findability_card');
  });

  testWidgets('typing an area suggests known places, and picking one fills the box', (tester) async {
    final controller = TextEditingController();
    await pumpScreen(tester, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: AreaField(controller: controller, label: 'City or area'))));
    await tester.enterText(find.byType(TextField), 'ike');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('area-Ikeja')));
    await settle(tester);
    expect(controller.text, 'Ikeja, Lagos');
    expect(find.byKey(const ValueKey('area-Ikeja')), findsNothing, reason: 'suggestions go once one is chosen');
  });
}
