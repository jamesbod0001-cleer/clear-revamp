// The Levels page must only promise what Cleer really does for each level (shared/rules.ts: the check time and the
// fee back). Perks that are not built are not shown.
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  LevelSpec of(CleerLevel l) => levelSpecs.firstWhere((s) => s.level == l);

  test('each level lists its real check time and fee back, from the shared rules', () {
    expect(CleerRules.inspectionStandard.inHours, 24);
    expect(CleerRules.inspectionGold.inHours, 12);
    expect(of(CleerLevel.silver).perks, containsAll(['24h auto-release', '10% of your fee back']));
    expect(of(CleerLevel.gold).perks, ['12h auto-release', '25% of your fee back', 'Priority support', 'Gold badge on your shop']);
    expect(of(CleerLevel.platinum).perks, ['12h auto-release', '25% of your fee back', 'Priority support', 'Platinum badge on your shop']);
    // Silver has no priority support: the staff queue only puts Gold and Platinum first.
    expect(of(CleerLevel.silver).perks, isNot(contains('Priority support')));
  });

  test('no level promises a perk that is not built', () {
    final all = levelSpecs.expand((s) => s.perks).join(' | ').toLowerCase();
    for (final notBuilt in ['lowest fees', 'account manager', 'same-day', 'featured']) {
      expect(all.contains(notBuilt), isFalse, reason: notBuilt);
    }
  });
}
