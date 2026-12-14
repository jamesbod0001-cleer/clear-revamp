import 'package:cleer/ui/storefront/widgets/edit_shop_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  final now = DateTime(2026, 12, 14, 10);
  Storefront shop({DateTime? nameChangedAt, String? logoKey}) => Storefront(
      id: 's', ownerId: 'me', handle: 'kemi-hair', name: 'Kemi Hair', status: 'LIVE', bio: 'Wigs and hair care', city: 'Ikeja',
      whatsapp: '+2348031234567', instagram: 'kemihair', hours: 'Mon to Sat, 9 to 6', deliveryInfo: 'Lagos in 1 day', returnsInfo: '7 days',
      nameChangedAt: nameChangedAt, logoKey: logoKey);

  test('only what changed is sent', () {
    final s = shop();
    Map<String, dynamic> changes({String name = 'Kemi Hair', String bio = 'Wigs and hair care', String instagram = 'kemihair', String? logoKey, bool logoChanged = false}) => shopChanges(s,
        name: name, bio: bio, city: 'Ikeja', hours: 'Mon to Sat, 9 to 6', whatsapp: '+2348031234567', instagram: instagram, delivery: 'Lagos in 1 day', returns: '7 days', logoKey: logoKey, logoChanged: logoChanged);
    expect(changes(), isEmpty);
    expect(changes(name: ' Kemi Hair Palace '), {'name': 'Kemi Hair Palace'});
    expect(changes(bio: '', instagram: 'kemi.hair'), {'bio': '', 'instagram': 'kemi.hair'});
    expect(changes(logoKey: 'storefronts/me/logo/1.jpg', logoChanged: true), {'logo': {'key': 'storefronts/me/logo/1.jpg'}});
    expect(changes(logoChanged: true), {'logo': null}, reason: 'removing the picture clears it');
  });

  test('the name is locked for 30 days after a change', () {
    expect(shopNameLockedUntil(shop(), now), isNull);
    expect(shopNameLockedUntil(shop(nameChangedAt: now.subtract(const Duration(days: 29))), now), now.add(const Duration(days: 1)));
    expect(shopNameLockedUntil(shop(nameChangedAt: now.subtract(const Duration(days: 30))), now), isNull);
  });

  Future<Map<String, dynamic>> open(WidgetTester tester, Storefront s, {bool saves = true, Future<String?> Function()? pick}) async {
    final sent = <String, dynamic>{};
    // Opened from a page underneath, as the shop screen opens it, so that saving can close it.
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => EditShopScreen(store: s, now: now, pickPicture: pick, resolvePicture: (_) async => null, act: (action, payload, [ok]) async {
                      sent[action] = payload;
                      return saves;
                    }))),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(500, 2400),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return sent;
  }

  testWidgets('one page holds the picture, name and everything buyers read', (tester) async {
    await open(tester, shop());
    for (final key in ['shop-avatar-edit', 'shop-name', 'shop-bio', 'shop-city', 'shop-hours', 'shop-whatsapp', 'shop-instagram', 'shop-delivery', 'shop-returns', 'shop-save']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.text('Courier pickup address'), findsOneWidget);
    expect(find.textContaining('once every 30 days'), findsOneWidget);
    expect(find.textContaining('/s/kemi-hair'), findsOneWidget);
    await snap(tester, 'edit_shop');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new name and picture are saved together', (tester) async {
    final sent = await open(tester, shop(), pick: () async => 'storefronts/me/logo/9.jpg');
    await tester.tap(find.byKey(const Key('shop-picture-choose')));
    await settle(tester);
    expect(find.text('Change picture'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('shop-name')), 'Kemi Hair Palace');
    await tester.tap(find.byKey(const Key('shop-save')));
    await settle(tester);
    expect(sent['update'], {'logo': {'key': 'storefronts/me/logo/9.jpg'}, 'name': 'Kemi Hair Palace'});
    expect(find.byType(EditShopScreen), findsNothing, reason: 'the page closes after saving');
  });

  testWidgets('a name changed less than 30 days ago cannot be typed over, and says when it can', (tester) async {
    await open(tester, shop(nameChangedAt: now.subtract(const Duration(days: 10))));
    expect(tester.widget<TextField>(find.byKey(const Key('shop-name'))).readOnly, isTrue);
    expect(find.text('You can change the name again on 3 January.'), findsOneWidget);
  });

  testWidgets('the page stays open when saving fails', (tester) async {
    final sent = await open(tester, shop(), saves: false);
    await tester.enterText(find.byKey(const Key('shop-bio')), 'Human hair wigs');
    await tester.tap(find.byKey(const Key('shop-save')));
    await settle(tester);
    expect(sent['update'], {'bio': 'Human hair wigs'});
    expect(find.byType(EditShopScreen), findsOneWidget);
  });
}
