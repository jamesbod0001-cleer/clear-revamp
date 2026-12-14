import 'package:cleer/ui/storefront/widgets/shop_avatar.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test('initials come from the first two words, or the first two letters of one word', () {
    expect(avatarInitials('Kemi Hair'), 'KH');
    expect(avatarInitials('Zainab'), 'ZA');
    expect(avatarInitials('  '), '·');
  });

  testWidgets('a shop without a picture shows its initials', (tester) async {
    await pumpScreen(tester, const Scaffold(body: ShopAvatar(name: 'Kemi Hair')));
    expect(find.text('KH'), findsOneWidget);
    expect(find.byType(PhosphorIcon), findsNothing, reason: 'no camera mark for buyers');
  });

  testWidgets('the owner sees a camera mark, and tapping the picture asks to change it', (tester) async {
    var taps = 0;
    await pumpScreen(tester, Scaffold(body: Center(child: ShopAvatar(name: 'Kemi Hair', onEdit: () => taps++))));
    expect(find.byType(PhosphorIcon), findsOneWidget);
    await tester.tap(find.byKey(const Key('shop-avatar-edit')));
    expect(taps, 1);
  });

  testWidgets('a picture that cannot be loaded falls back to the initials', (tester) async {
    await pumpScreen(tester, Scaffold(body: ShopAvatar(name: 'Kemi Hair', logoKey: 'storefronts/me/logo/1.jpg', resolve: (_) async => null)));
    await settle(tester);
    expect(find.text('KH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
