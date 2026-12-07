import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phone = StoreListing(id: 'p', title: 'Phone', price: 300000, category: 'physical_goods', stock: 3);
  const kase = StoreListing(id: 'c', title: 'Case', price: 10000, category: 'physical_goods', stock: 5);
  const charger = StoreListing(id: 'h', title: 'Charger', price: 15000, category: 'physical_goods');
  const kit = StoreListing(id: 'k', title: 'Kit', price: 320000, category: 'physical_goods', bundleItems: [(listingId: 'p', quantity: 1), (listingId: 'c', quantity: 2), (listingId: 'h', quantity: 1)]);

  test('a bundle can be bought while every item has enough, and shows its real saving', () {
    final v = BundleView.of(kit, [phone, kase, charger, kit])!;
    expect(v.includes, 'Phone · Case ×2 · Charger');
    expect(v.stock, 2, reason: '5 cases make 2 bundles');
    expect(v.worth, 335000);
    expect(BundleView.of(phone, [phone]), isNull);
  });

  test('a missing or hidden item makes the bundle sold out', () {
    expect(BundleView.of(kit, [phone, charger])!.stock, 0);
    const hidden = StoreListing(id: 'c', title: 'Case', price: 10000, category: 'physical_goods', stock: 5, active: false);
    expect(BundleView.of(kit, [phone, hidden, charger])!.stock, 0);
  });
}
