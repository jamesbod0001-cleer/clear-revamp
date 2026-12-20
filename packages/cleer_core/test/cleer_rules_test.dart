import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('inspectionWindow', () {
    test('meetup releases instantly', () {
      expect(CleerRules.inspectionWindow(deliveryMethod: 'MEETUP', isPerishable: true, sellerGoldOrAbove: true), Duration.zero);
    });
    test('perishable is 2h, even for Gold', () {
      expect(CleerRules.inspectionWindow(deliveryMethod: 'COURIER', isPerishable: true, sellerGoldOrAbove: false), const Duration(hours: 2));
      expect(CleerRules.inspectionWindow(deliveryMethod: 'RIDER', isPerishable: true, sellerGoldOrAbove: true), const Duration(hours: 2));
    });
    test('standard 24h, Gold 12h', () {
      expect(CleerRules.inspectionWindow(deliveryMethod: 'BUS', isPerishable: false, sellerGoldOrAbove: false), const Duration(hours: 24));
      expect(CleerRules.inspectionWindow(deliveryMethod: 'COURIER', isPerishable: false, sellerGoldOrAbove: true), const Duration(hours: 12));
    });
  });

  group('reminders', () {
    test('24h → 12h, 4h, 1h', () {
      expect(CleerRules.remindersFor(const Duration(hours: 24)), const [Duration(hours: 12), Duration(hours: 4), Duration(hours: 1)]);
    });
    test('12h Gold window drops the 12h reminder', () {
      expect(CleerRules.remindersFor(const Duration(hours: 12)), const [Duration(hours: 4), Duration(hours: 1)]);
    });
    test('2h → 1h, 15m', () {
      expect(CleerRules.remindersFor(const Duration(hours: 2)), const [Duration(hours: 1), Duration(minutes: 15)]);
    });
  });

  group('urgencyPhase', () {
    const day = Duration(hours: 24);
    test('thresholds for 24h', () {
      expect(urgencyPhase(left: const Duration(hours: 13), window: day), UrgencyPhase.calm);
      expect(urgencyPhase(left: const Duration(hours: 12), window: day), UrgencyPhase.soon);
      expect(urgencyPhase(left: const Duration(hours: 5), window: day), UrgencyPhase.soon);
      expect(urgencyPhase(left: const Duration(hours: 4), window: day), UrgencyPhase.urgent);
      expect(urgencyPhase(left: Duration.zero, window: day), UrgencyPhase.closed);
    });
    test('thresholds for 2h', () {
      const w = Duration(hours: 2);
      expect(urgencyPhase(left: const Duration(minutes: 61), window: w), UrgencyPhase.calm);
      expect(urgencyPhase(left: const Duration(minutes: 30), window: w), UrgencyPhase.soon);
      expect(urgencyPhase(left: const Duration(minutes: 20), window: w), UrgencyPhase.urgent);
    });
    test('paused wins', () {
      expect(urgencyPhase(left: const Duration(hours: 1), window: day, paused: true), UrgencyPhase.paused);
    });
  });

  test('limits are account limits', () {
    expect(CleerRules.limitFor(KycTierRule.phone), 50000);
    expect(CleerRules.limitFor(KycTierRule.id), 50000); // a day, with NIN or BVN
    expect(CleerRules.limitFor(KycTierRule.business), 20000000);
  });

  test('toLagos is UTC+1', () {
    expect(toLagos(DateTime.utc(2026, 10, 30, 23)).hour, 0);
  });
}
