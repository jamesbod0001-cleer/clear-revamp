import 'dart:async';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/payment_links/widgets/payment_links_screen.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

class Links extends UserPaymentLinks {
  bool fail = true;
  int reads = 0;
  @override
  Future<List<PaymentLink>> build() async {
    reads++;
    if (fail) throw StateError('network');
    return const [
      PaymentLink(id: 'one', title: 'Active item', slug: 'one', handle: 'shop'),
      PaymentLink(
        id: 'two',
        title: 'Paused item',
        slug: 'two',
        handle: 'shop',
        active: false,
      ),
    ];
  }
}

void main() {
  testWidgets(
    'payment links show a read failure rather than zero links, and retry works',
    (tester) async {
      final links = Links();
      await pumpScreen(
        tester,
        const PaymentLinksScreen(),
        overrides: [userPaymentLinksProvider.overrideWith(() => links)],
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Active item'), findsNothing);
      expect(tester.takeException(), isNull);
      links.fail = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Active item'), findsOneWidget);
      expect(find.text('Paused item'), findsOneWidget);
      expect(links.reads, greaterThan(1));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'referral failure offers a retry and does not render fake earnings',
    (tester) async {
      await pumpScreen(
        tester,
        const ReferralsScreen(),
        overrides: [
          referralSummaryProvider.overrideWith(
            (ref) async => throw StateError('network'),
          ),
        ],
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Available to withdraw'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
