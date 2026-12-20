import 'package:cleer/domain/providers/proposals/proposals_provider.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/levels/widgets/proposed_levels_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

// The first deal is free (owner, 19 Dec 2026). The level perks ship switched off; their screens are shown here as they look when switched on.
void main() {
  test('the first deal is free; level perks are switched off in the app', () {
    expect(CleerRules.firstDealsFreeOn, isTrue);
    expect(CleerRules.levelPerksOn, isFalse);
  });

  test('the server’s answers are read, and a missing or partial one is no offer', () {
    expect(feeOfferFromJson({'dealNo': 3, 'of': 5}), (dealNo: 3, of: 5));
    expect(feeOfferFromJson(null), isNull);
    expect(feeOfferFromJson({'dealNo': 3}), isNull);
    expect(ProposedLevels.fromJson({'on': false}), isNull);
  });

  testWidgets('Fee-2: a free deal shows "Free · deal 3 of your first 5" and the buyer pays the price alone', (tester) async {
    await pumpScreen(tester, Scaffold(body: Padding(
      padding: const EdgeInsets.all(16),
      child: PaymentBreakdownCard(
        breakdown: PaymentBreakdown.of(item: 450000, delivery: 2500, feeWaived: true),
        freeDeal: (dealNo: 3, of: 5),
      ),
    )));
    expect(find.text('Free · deal 3 of your first 5'), findsOneWidget);
    expect(find.textContaining('452,500'), findsWidgets);
  });

  testWidgets('Back-5: Silver, 2 more deals to Gold, each level with its need and perk, and what counts', (tester) async {
    final data = ProposedLevels.fromJson({
      'on': true, 'level': 'SILVER', 'deals': 38, 'trust': 82,
      'next': {'level': 'GOLD', 'dealsLeft': 2, 'trustNeeded': 80, 'trustMet': true},
      'levels': [
        {'level': 'SILVER', 'deals': 10, 'trust': 0},
        {'level': 'GOLD', 'deals': 40, 'trust': 80},
        {'level': 'PLATINUM', 'deals': 150, 'trust': 90},
      ],
      'minDeal': 2000, 'samePersonPerYear': 3,
    })!;
    await pumpScreen(tester, ProposedLevelsScreen(data: data), size: const Size(390, 1400));
    expect(find.text('You are Silver'), findsOneWidget);
    expect(find.text('2 more deals to Gold'), findsOneWidget);
    expect(find.text('38 of 40 deals · trust 82 ✓'), findsOneWidget);
    expect(find.text('Where everyone starts'), findsWidgets);
    expect(find.text('10 deals completed'), findsOneWidget);
    expect(find.text('Fee back on 1 deal a month'), findsOneWidget);
    expect(find.text('40 deals · trust 80+'), findsOneWidget);
    expect(find.text('Lower fee'), findsOneWidget);
    expect(find.textContaining('Early payout'), findsNothing, reason: 'Cleer never pays a seller before the buyer confirms');
    expect(find.text('150 deals · trust 90+'), findsOneWidget);
    expect(find.text('Same-day payout'), findsOneWidget);
    expect(find.text('What counts'), findsOneWidget);
    expect(find.text('Deals finished with no dispute lost'), findsOneWidget);
    expect(find.text('Buying and selling both count'), findsOneWidget);
    expect(find.textContaining('Deals under'), findsOneWidget);
    expect(find.text('More than 3 deals a year with the same person'), findsOneWidget);
  });
}
