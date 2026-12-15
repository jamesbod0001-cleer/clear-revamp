import 'package:cleer/ui/storefront/import/import_products_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test('the server’s answer is read into drafts and counts of pictures left out', () {
    final r = importReadOf({
      'drafts': [{'title': ' Curly wig ', 'price': 30000, 'description': null, 'category': 'physical_goods', 'photoKey': 'k1'}, {'title': ''}, 'junk'],
      'skipped': [{'key': 'a', 'reason': 'NOT_A_PRODUCT'}, {'key': 'b', 'reason': 'UNAVAILABLE'}, {'key': 'c', 'reason': 'UNREADABLE'}],
    });
    expect(r.drafts.map((d) => [d.title, d.price, d.photoKey]), [['Curly wig', 30000, 'k1']]);
    expect([r.notProducts, r.unavailable, r.unreadable], [1, 1, 1]);
    expect(importReadOf('nonsense').drafts, isEmpty);
  });

  test('a draft is ready once it has a name and a price, and is saved as a listing with its picture', () {
    final d = ImportDraft(title: 'Curly wig', photoKey: 'k1');
    expect(d.ready, isFalse);
    d.price = 30000;
    expect(d.ready, isTrue);
    expect(d.toListing(), {'title': 'Curly wig', 'price': 30000, 'description': '', 'category': 'physical_goods', 'photos': [{'key': 'k1'}], 'deliveryMethods': ['COURIER', 'MEETUP']});
  });

  /// The page with a made-up gallery and server. [pictures] maps each chosen key to what reading it gives.
  Future<List<Map<String, dynamic>>> open(WidgetTester tester, {Map<String, ImportRead>? pictures, List<ImportDraft> page = const [], String? Function(ImportDraft)? refuse, int? dealsDone}) async {
    final published = <Map<String, dynamic>>[];
    final read = pictures ?? {
      'k1': (drafts: [ImportDraft(title: 'Curly wig', price: 30000, photoKey: 'k1')], notProducts: 0, unreadable: 0, unavailable: 0),
      'k2': (drafts: [ImportDraft(title: 'Bone straight 22 inches', photoKey: 'k2')], notProducts: 0, unreadable: 0, unavailable: 0),
      'k3': (drafts: <ImportDraft>[], notProducts: 1, unreadable: 0, unavailable: 0),
    };
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ImportProductsScreen(
                      service: ImportService(
                        dealsDone: dealsDone,
                        pick: (max) async => read.keys.take(max).toList(),
                        readPicture: (key) async => read[key]!,
                        readLink: (url) async => page,
                        thumb: (key) => Container(height: 64, color: const Color(0xFFDDE3EA)),
                        publish: (draft) async {
                          final no = refuse?.call(draft);
                          if (no == null) published.add(draft.toListing());
                          return no;
                        },
                      ),
                    ))),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(430, 2200),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return published;
  }

  testWidgets('the page names the five apps and offers pictures first, a page link second', (tester) async {
    await open(tester);
    for (final app in ['WhatsApp', 'Instagram', 'Facebook', 'X', 'TikTok']) {
      expect(find.text(app), findsOneWidget, reason: app);
    }
    expect(find.text('Choose screenshots or photos'), findsOneWidget);
    expect(find.text('Or paste a page link'), findsOneWidget);
    expect(find.textContaining('may not work for every page'), findsOneWidget);
    expect(find.byKey(const Key('import-publish')), findsNothing, reason: 'nothing to add yet');
    expect(tester.takeException(), isNull);
  });

  testWidgets('pictures become drafts to check; one without a price cannot be added until a price is typed', (tester) async {
    final published = await open(tester);
    await tester.tap(find.byKey(const Key('import-pick')));
    await settle(tester);
    expect(find.text('Check 2 products'), findsOneWidget);
    expect(find.text('1 picture had no product in it and was left out.'), findsOneWidget);
    expect(find.text('Add a price'), findsOneWidget);
    expect(find.text('Add 1 product to my shop'), findsOneWidget);
    expect(find.text('1 product needs a price before it can be added.'), findsOneWidget);
    await snap(tester, 'import_products');
    expect(published, isEmpty, reason: 'nothing is added before the seller taps the button');

    await tester.enterText(find.byKey(const Key('draft-price')).last, '45000');
    await settle(tester);
    expect(find.text('Add 2 products to my shop'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-publish')));
    await settle(tester);
    expect(published.map((p) => [p['title'], p['price']]), [['Curly wig', 30000], ['Bone straight 22 inches', 45000]]);
    expect(find.byType(ImportProductsScreen), findsNothing, reason: 'back to the shop once everything is added');
    expect(find.text('2 products added'), findsOneWidget);
  });

  testWidgets('a new shop is told a price is above its limit on the draft, before anything is sent', (tester) async {
    final published = await open(tester, dealsDone: 0, pictures: {
      'k1': (drafts: [ImportDraft(title: 'Frontal wig', price: 85000, photoKey: 'k1')], notProducts: 0, unreadable: 0, unavailable: 0),
      'k2': (drafts: [ImportDraft(title: 'Wig cap', price: 2000, photoKey: 'k2')], notProducts: 0, unreadable: 0, unavailable: 0),
    });
    await tester.tap(find.byKey(const Key('import-pick')));
    await settle(tester);
    expect(find.byKey(const Key('draft-over-cap')), findsOneWidget);
    expect(find.textContaining('one item can cost at most ₦50,000'), findsOneWidget);
    expect(find.text('1 product is above the new-shop price limit'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-publish')));
    await settle(tester);
    expect(published.map((p) => p['title']), ['Wig cap'], reason: 'the one above the limit is never sent');
    // Lowering the price clears the warning.
    await tester.enterText(find.byKey(const Key('draft-price')), '45000');
    await settle(tester);
    expect(find.byKey(const Key('draft-over-cap')), findsNothing);
  });

  testWidgets('when every draft is above the limit the button says to lower the price, not to add one', (tester) async {
    await open(tester, dealsDone: 0, pictures: {'k1': (drafts: [ImportDraft(title: 'Frontal wig', price: 85000, photoKey: 'k1')], notProducts: 0, unreadable: 0, unavailable: 0)});
    await tester.tap(find.byKey(const Key('import-pick')));
    await settle(tester);
    expect(find.text('Lower the price to continue'), findsOneWidget);
    expect(find.text('Add a price to continue'), findsNothing);
    await tester.enterText(find.byKey(const Key('draft-price')), '45000');
    await settle(tester);
    expect(find.text('Lower the price to continue'), findsNothing);
  });

  testWidgets('a shop with 3 completed deals has no price limit', (tester) async {
    await open(tester, dealsDone: 3, pictures: {'k1': (drafts: [ImportDraft(title: 'Frontal wig', price: 85000, photoKey: 'k1')], notProducts: 0, unreadable: 0, unavailable: 0)});
    await tester.tap(find.byKey(const Key('import-pick')));
    await settle(tester);
    expect(find.byKey(const Key('draft-over-cap')), findsNothing);
  });

  testWidgets('a draft can be removed, and one the shop refuses stays with the reason', (tester) async {
    final published = await open(tester, refuse: (d) => d.title.startsWith('Curly') ? 'While your shop is new, one item can cost at most ₦50,000.' : null);
    await tester.tap(find.byKey(const Key('import-pick')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('draft-remove')).last);
    await settle(tester);
    expect(find.text('Check 1 product'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-publish')));
    await settle(tester);
    expect(published, isEmpty);
    expect(find.textContaining('one item can cost at most'), findsOneWidget);
    expect(find.byType(ImportProductsScreen), findsOneWidget);
  });

  testWidgets('a page link that cannot be read points back to pictures', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('import-link')), 'instagram.com/kemihair');
    await settle(tester);
    await tester.tap(find.byKey(const Key('import-read-link')));
    await settle(tester);
    expect(find.text('We couldn\'t read products from that page. Use screenshots or photos instead.'), findsOneWidget);
  });
}
