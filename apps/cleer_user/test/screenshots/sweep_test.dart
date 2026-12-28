import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/badge/widgets/seller_badge_screen.dart';
import 'package:cleer/ui/chat/widgets/agreement_chat_screen.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart';
import 'package:cleer/ui/kyb/widgets/business_verification_screen.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/payment_links/widgets/payment_links_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/account_security_screen.dart';
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_screen.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart';
import 'package:cleer/ui/security/verify_link/verify_link_screen.dart';
import 'package:cleer/ui/statements/statement_screens.dart';
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart';
import 'package:cleer/ui/support/widgets/support_chat_screen.dart';
import 'package:cleer/ui/trusted/trusted_person_screens.dart';
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  testWidgets('verify_link', (tester) async {
    await pumpScreen(tester, const VerifyLinkScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_verify_link');
  });
  testWidgets('referrals', (tester) async {
    await pumpScreen(tester, const ReferralsScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_referrals');
  });
  testWidgets('payment_links', (tester) async {
    await pumpScreen(tester, const PaymentLinksScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_payment_links');
  });
  testWidgets('storefront', (tester) async {
    await pumpScreen(tester, const MyStorefrontScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_storefront');
  });
  testWidgets('badge', (tester) async {
    await pumpScreen(tester, SellerBadgeScreen(storeName: 'Tunde’s Gadgets', initials: 'TB', storeUrl: 'cleerpayments.com/tunde'), overrides: guestOverrides);
    await snap(tester, 'sc_badge');
  });
  testWidgets('levels', (tester) async {
    await pumpScreen(tester, const LevelsScreen(current: CleerLevel.silver, completed: 34), overrides: guestOverrides);
    await snap(tester, 'sc_levels');
  });
  testWidgets('wallet', (tester) async {
    await pumpScreen(tester, const WalletComingSoonScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_wallet');
  });
  testWidgets('support', (tester) async {
    await pumpScreen(tester, const SupportChatScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_support');
  });
  testWidgets('delivery', (tester) async {
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), overrides: guestOverrides);
    await settleArt(tester);
    await snap(tester, 'sc_delivery');
  });
  testWidgets('dispute', (tester) async {
    await pumpScreen(tester, const DisputeScreen(agreementId: 'a5'), overrides: guestOverrides);
    await snap(tester, 'sc_dispute');
  });
  testWidgets('chat', (tester) async {
    await pumpScreen(tester, const AgreementChatScreen(agreementId: 'a1'), overrides: guestOverrides);
    await snap(tester, 'sc_chat');
  });
  testWidgets('payout', (tester) async {
    await pumpScreen(tester, const PayoutDestinationScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_payout');
  });
  testWidgets('security', (tester) async {
    await pumpScreen(tester, const AccountSecurityScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_security');
  });
  testWidgets('notifs', (tester) async {
    await pumpScreen(tester, const ManageNotificationsScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_notifs');
  });
  testWidgets('statements', (tester) async {
    await pumpScreen(tester, StatementsScreen(onOpenMonth: (_) {}), overrides: guestOverrides);
    await snap(tester, 'sc_statements');
  });
  testWidgets('kyb', (tester) async {
    await pumpScreen(tester, const BusinessVerificationScreen(), overrides: guestOverrides);
    await snap(tester, 'sc_kyb');
  });
  testWidgets('accept', (tester) async {
    await pumpScreen(tester, const AcceptAgreementScreen(shortCode: 'R3LM8A', action: null), overrides: guestOverrides);
    await snap(tester, 'sc_accept');
  });
  testWidgets('trusted', (tester) async {
    await pumpScreen(tester, TrustedPersonSetupScreen(agreement: SampleData.ongoingAgreements.first), overrides: guestOverrides);
    await snap(tester, 'sc_trusted');
  });
  testWidgets('receipt', (tester) async {
    await pumpScreen(tester, const ReceiptScreen(agreementId: 'a1', counterpartyName: 'Chioma Okafor'), overrides: guestOverrides);
    await snap(tester, 'sc_receipt');
  });
}
