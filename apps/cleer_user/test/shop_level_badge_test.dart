// The shop's level badge shows the level the seller's account really holds (the server applies every condition),
// not one worked out from the number of finished deals.
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SellerProfile from(Map<String, dynamic> profile) => SellerProfile.fromJson({'profile': profile});

  test('many deals without the other conditions do not show a higher level', () {
    // 250 finished deals, but the server says Silver (no verified ID): the badge says Silver.
    expect(levelName(from({'completed': 250, 'sellerLevel': 'SILVER'})), 'Silver seller');
    expect(levelName(from({'completed': 250, 'sellerLevel': 'PLATINUM'})), 'Platinum seller');
    expect(levelName(from({'completed': 60, 'sellerLevel': 'GOLD'})), 'Gold seller');
    expect(levelName(from({'completed': 30, 'sellerLevel': 'BRONZE'})), 'Bronze seller');
  });

  test('no level yet, or a paused seller, shows as a new seller', () {
    expect(levelName(from({'completed': 0, 'sellerLevel': null})), 'New seller');
  });

  test('a sample shop with no level from the server is read from its finished deals', () {
    expect(levelName(const SellerProfile(completed: 30)), 'Silver seller');
    expect(levelName(const SellerProfile()), 'New seller');
  });
}
