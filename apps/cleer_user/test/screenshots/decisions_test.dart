// The pages built from the owner's decisions of 9 Dec 2026, as PNGs (SHOTS=dir, else build/shots):
// report and block, blocked people, the complaint promises, the lost parcel, the return in each state, the seller page.
import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/chat/widgets/agreement_chat_screen.dart' show ScamWarningCard;
import 'package:cleer/ui/delivery/widgets/delivery_edge_screens.dart';
import 'package:cleer/ui/disputes/widgets/dispute_money_card.dart';
import 'package:cleer/ui/security/blocked/blocked_people.dart';
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer/ui/trust/complaint_screen.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

class _Kyc extends Fake implements KycRepository {
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]) async {
    if (action == 'myBlocks') {
      return const Success({'blocks': [
        {'userId': 'adaeze', 'name': 'Adaeze Okafor', 'at': '2026-12-09T10:00:00Z'},
        {'userId': 'musa', 'name': 'Musa Bello', 'at': '2026-11-28T16:20:00Z'},
      ]});
    }
    return const Success({'ok': true});
  }
}

Widget _page(String title, Widget child) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child),
    );

void main() {
  final off = [guestModeProvider.overrideWith(_GuestOff.new)];
  final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.disputed);

  testWidgets('report and block', (tester) async {
    final warning = ChatMessage(id: 'w1', senderId: 'SYSTEM', kind: ChatKind.warning, createdAt: DateTime(2026, 12, 9, 10),
        body: 'This is not Cleer. Real Cleer staff only reply in Help & support, never in a deal chat, and never ask for a release, PIN or code.',
        flagReason: 'FAKE_STAFF', aboutUserId: 'adaeze');
    await pumpScreen(tester, _page('Chat', ScamWarningCard(message: warning, agreementId: 'a1', forMe: true)), overrides: [...off, kycRepositoryProvider.overrideWithValue(_Kyc())]);
    await snap(tester, '01_report_and_block');
  });

  testWidgets('blocked people', (tester) async {
    await pumpScreen(tester, const BlockedPeopleScreen(), overrides: [...off, kycRepositoryProvider.overrideWithValue(_Kyc())]);
    await snap(tester, '02_blocked_people');
  });

  testWidgets('complaint', (tester) async {
    await pumpScreen(tester, const ComplaintScreen(), size: const Size(390, 1500), overrides: off);
    await snap(tester, '03_complaint');
  });

  testWidgets('lost parcel', (tester) async {
    final quiet = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.inProgress);
    await pumpScreen(tester, LostParcelScreen(agreement: quiet, isBuyer: true, courierName: 'GIG Logistics', quietAt: DateTime(2026, 12, 9, 11)), size: const Size(390, 1100), overrides: off);
    await snap(tester, '04_lost_parcel_buyer');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpScreen(tester, LostParcelScreen(agreement: quiet, isBuyer: false, courierName: 'GIG Logistics', quietAt: DateTime(2026, 12, 9, 11)), size: const Size(390, 1100), overrides: off);
    await snap(tester, '05_lost_parcel_seller');
  });

  Future<bool> ok(String a, String b) async => true;
  final due = DateTime(2026, 12, 11, 15);
  final cases = {
    '06_return_buyer_book': (false, const DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER')),
    '07_return_buyer_waiting': (false, DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true,
        returnPayer: 'SELLER', returnState: 'WAITING_FOR_SELLER', returnPrice: 3100, returnPaymentId: 'p', returnPayDueAt: due)),
    '08_return_seller_pay': (true, DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true,
        returnPayer: 'SELLER', returnState: 'WAITING_FOR_SELLER', returnPrice: 3100, returnPaymentId: 'p', returnPayDueAt: due)),
    '09_return_buyer_booked': (false, const DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER', returnState: 'BOOKED')),
    '10_return_seller_booked': (true, const DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER', returnState: 'BOOKED')),
    '11_return_buyer_pays': (false, const DisputeCase(id: 'd', agreementId: 'a', reason: 'CANCEL_NOT_ANSWERED', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'BUYER')),
  };
  for (final e in cases.entries) {
    testWidgets(e.key, (tester) async {
      await pumpScreen(tester, _page('Problem reported', DisputeReturnCard(agreement: deal, iAmSeller: e.value.$1, dispute: e.value.$2, onAction: ok)), size: const Size(390, 1300), overrides: off);
      await snap(tester, e.key);
    });
  }

  testWidgets('public seller page', (tester) async {
    await pumpScreen(tester, const PublicStorefrontScreen(handle: 'bimbosbakes'), size: const Size(390, 1500), overrides: [
      ...off,
      authUseCaseProvider.overrideWith(_SignedIn.new),
      publicStorefrontProvider('bimbosbakes').overrideWith((ref) async => const Storefront(
            id: 'shop', ownerId: 'bimbo', handle: 'bimbosbakes', name: 'Bimbo’s Bakes', status: 'LIVE', verifiedSellerName: 'Bimbo Adeyemi', isRegisteredBusiness: true,
            listings: [StoreListing(id: 'cake', title: 'Birthday cake', price: 25000, category: 'physical_goods', stock: 3)],
          )),
      sellerProfileProvider('bimbosbakes').overrideWith((ref) async => SellerProfile(
            verified: true, business: true, bankInName: true, trust: 88, completed: 142, lostDisputes: 0, reviewCount: 2, average: 4.9,
            reviews: [SellerReview(stars: 5, name: 'Amaka', comment: 'Cake came exactly like the picture. On time.')],
          )),
    ]);
    await snap(tester, '12_seller_page');
    await tester.tap(find.textContaining('Reviews ·'));
    await settle(tester);
    await snap(tester, '13_seller_page_reviews');
  });
}
